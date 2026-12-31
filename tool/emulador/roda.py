#!/usr/bin/env python3
"""Teste do gravador num Android emulado.

Corre de mentira (uma posição por segundo no GPS do emulador), derruba o app de
propósito e compara o que ele salvou com o que foi corrido de verdade.

    python3 tool/emulador/roda.py <cenário>      # com o emulador ligado
"""
import json
import math
import os
import re
import socket
import sqlite3
import subprocess
import sys
import threading
import time
import traceback
import urllib.parse
import urllib.request

PKG = "br.com.julio.pace"
PORT = 8787
OUT = os.environ.get("SAIDA", "/tmp/saida")
APK = os.environ.get("APK", "app-release.apk")
LAT, LON = -22.8, -45.2


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)
    with open(f"{OUT}/roda.txt", "a") as f:
        print(time.strftime("%H:%M:%S"), *a, file=f)


def adb(*args, timeout=60, check=False):
    r = subprocess.run(["adb", *args], capture_output=True, text=True, timeout=timeout, errors="replace")
    if check and r.returncode:
        raise RuntimeError(f"adb {' '.join(args)}: {r.stdout}{r.stderr}")
    return (r.stdout + r.stderr).strip()


def sh(cmd, timeout=60):
    return adb("shell", cmd, timeout=timeout)


def api(path, tries=1, wait=0.5, timeout=20, **q):
    """Pergunta ao app. Nulo se ele não está no ar."""
    url = f"http://127.0.0.1:{PORT}{path}" + ("?" + urllib.parse.urlencode(q) if q else "")
    for i in range(tries):
        try:
            with urllib.request.urlopen(url, timeout=timeout) as r:
                return json.loads(r.read().decode())
        except Exception:
            if i + 1 < tries:
                time.sleep(wait)
    return None


class Corrida(threading.Thread):
    """A pessoa correndo: rumo norte, com um leve zigue-zague, 3 m/s."""

    def __init__(self):
        super().__init__(daemon=True)
        self.x = 0.0
        self.vel = 3.0
        self.fora = 0.0  # erro do GPS: metros para o leste do lugar certo
        self.sinal = True
        self.fim = False
        self.log = []
        self.sock = None
        self.surdo = 0

    def conecta(self):
        s = socket.create_connection(("127.0.0.1", 5554), timeout=5)
        s.settimeout(3)
        time.sleep(0.3)
        banner = s.recv(4096).decode(errors="replace")
        if "auth" in banner.lower():
            token = open(os.path.expanduser("~/.emulator_console_auth_token")).read().strip()
            s.sendall(f"auth {token}\n".encode())
            time.sleep(0.2)
            s.recv(4096)
        self.sock = s

    def onde(self, x):
        return LAT + x / 111195, LON + (20 * math.sin(x / 260) + self.fora) / (111195 * math.cos(math.radians(LAT)))

    def run(self):
        nxt = time.time()
        while not self.fim:
            if self.sinal:
                la, lo = self.onde(self.x)
                try:
                    if self.sock is None:
                        self.conecta()
                    self.sock.sendall(f"geo fix {lo:.7f} {la:.7f} 540 12 {self.vel * 1.94384:.2f}\n".encode())
                    try:
                        self.sock.settimeout(0.02)
                        self.sock.recv(4096)
                    except Exception:
                        pass
                    self.surdo = 0
                except Exception as e:
                    if self.sock is not None or self.surdo == 0:
                        log("console:", e)
                    self.sock = None
                    self.surdo += 1
                    if self.surdo > 20:
                        # O próprio emulador morreu: não diz nada sobre o app. O workflow tenta de novo.
                        log("o emulador caiu")
                        os._exit(3)
            self.log.append((time.time(), self.x))
            nxt += 1
            time.sleep(max(0, nxt - time.time()))
            self.x += self.vel

    def em(self, t):
        """Metros corridos de verdade até o instante t."""
        a = None
        for w, x in self.log:
            if w > t:
                break
            a = x
        return a or 0.0


class Cena:
    def __init__(self, nome):
        self.nome = nome
        self.c = Corrida()
        self.r = {"cenario": nome, "conferencias": [], "medidas": {}}
        self.falas = {}
        self.toques = {}
        self.escuro = False

    # ---------------------------------------------------------------- ajudantes
    def ok(self, nome, passou, detalhe=""):
        self.r["conferencias"].append({"nome": nome, "ok": bool(passou), "detalhe": str(detalhe)})
        log("OK  " if passou else "FALHOU", nome, "|", detalhe)

    def mede(self, nome, v):
        self.r["medidas"][nome] = v
        log("medida", nome, "=", v)

    def foto(self, nome):
        try:
            b = subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True, timeout=25).stdout
            with open(f"{OUT}/{nome}.png", "wb") as f:
                f.write(b)
        except Exception as e:
            log("sem foto:", nome, type(e).__name__)

    def situ(self, **k):
        s = api("/situacao", **k)
        if s:
            for f in s["falou"]:
                self.falas[(f["at"], f["text"])] = True
            for f in s["tocou"]:
                self.toques[(f["at"], f["text"])] = f["ok"]
        return s

    def pid(self, proc=""):
        p = sh(f"pidof {PKG}{proc}")
        return p.split()[0] if p.strip() and p.split()[0].isdigit() else None

    def espera(self, seg, passo=5):
        """Deixa correr, acompanhando."""
        t = time.time() + seg
        while time.time() < t:
            self.situ()
            if self.escuro and "Awake" in sh("dumpsys power | grep mWakefulness="):
                log("algum app acendeu a tela: apagando de novo")
                self.apaga()
            time.sleep(min(passo, max(0.1, t - time.time())))

    def ate(self, cond, limite, passo=0.5):
        """Segundos até a condição valer; nulo se não valeu."""
        t0 = time.time()
        while time.time() - t0 < limite:
            try:
                if cond():
                    return round(time.time() - t0, 1)
            except Exception:
                pass
            time.sleep(passo)
        return None

    def porta(self):
        adb("forward", f"tcp:{PORT}", f"tcp:{PORT}")

    def raiz(self):
        adb("root")
        time.sleep(2)
        adb("wait-for-device", timeout=120)
        self.porta()

    def apaga(self):
        self.escuro = True
        sh("input keyevent 223")

    def acende(self):
        self.escuro = False
        sh("input keyevent 224")
        time.sleep(0.5)
        sh("wm dismiss-keyguard")

    def abre(self):
        sh(f"am start -n {PKG}/.MainActivity -a android.intent.action.MAIN -c android.intent.category.LAUNCHER")

    def tarefa(self):
        s = sh("am stack list")
        m = re.search(r"taskId=(\d+): " + re.escape(PKG), s)
        return m.group(1) if m else None

    def arrasta(self):
        """Fecha o app na lista de recentes."""
        t = self.tarefa()
        r = sh(f"am stack remove {t}") if t else "sem tarefa"
        log("fechado nos recentes: tarefa", t, r)
        return t

    def caixa(self):
        """Linhas da caixa-preta mais nova."""
        f = sh(f"ls -t /data/data/{PKG}/files/gps/*.log").splitlines()
        if not f:
            return []
        self.arq = f[0].strip()
        return sh(f"cat {self.arq}", timeout=60).splitlines()

    def eventos(self):
        return [l.split(",", 3) for l in self.caixa() if l.startswith("E,")]

    # ---------------------------------------------------------------- preparo
    def prepara(self, tempo_todo=True, bateria=True):
        self.raiz()
        log("Android", sh("getprop ro.build.version.release"), "API", sh("getprop ro.build.version.sdk"))
        log(adb("install", "-r", "-g", APK, timeout=300))
        for p in ("ACCESS_FINE_LOCATION", "ACCESS_COARSE_LOCATION", "ACCESS_BACKGROUND_LOCATION", "POST_NOTIFICATIONS"):
            sh(f"pm grant {PKG} android.permission.{p}")
        if not tempo_todo:
            sh(f"pm revoke {PKG} android.permission.ACCESS_BACKGROUND_LOCATION")
        sh(f"dumpsys deviceidle whitelist {'+' if bateria else '-'}{PKG}")
        sh("settings put global stay_on_while_plugged_in 0")
        sh("settings put system screen_off_timeout 600000")
        sh("locksettings set-disabled true")
        sh("cmd location set-location-enabled true")
        sh("dumpsys battery unplug")
        # Sem animações (o app respeita): o emulador desenha por software e já caiu por isso.
        for a in ("window_animation_scale", "transition_animation_scale", "animator_duration_scale"):
            sh(f"settings put global {a} 0")
        # "Pixel Launcher não está respondendo" já cobriu a tela no meio de um teste.
        sh("settings put global hide_error_dialogs 1")
        sh("logcat -G 8M; logcat -c")
        self.c.start()
        time.sleep(3)
        self.acende()
        self.abre()
        s = self.situ(tries=60, wait=1)
        self.ok("app abriu", s is not None, s and s["estado"])
        api("/perfil", tries=3)
        sh(f"am force-stop {PKG}")
        self.abre()
        s = self.situ(tries=60, wait=1)
        time.sleep(4)
        log("celular:", api("/celular"))
        self.r["celular"] = api("/celular")

    def comeca(self, seg=45, **q):
        api("/comecar", tries=2, timeout=30, **q)
        t0 = time.time()
        self.t0 = t0
        n = self.ate(lambda: (self.situ() or {}).get("pontos", 0) >= 3, 90)
        self.ok("primeiros pontos chegaram", n is not None, f"em {n} s")
        self.p0, self.g0 = self.pid(), self.pid(":gps")
        self.ok("dois processos separados", self.p0 and self.g0 and self.p0 != self.g0, f"app {self.p0}, gravador {self.g0}")
        self.espera(seg)

    # ---------------------------------------------------------------- fim
    def termina(self, tolera=0.03, folga=12):
        s = self.situ(tries=20, wait=1)
        if not s:
            self.ok("app no ar para terminar", False)
            return None
        t1 = time.time()
        f = api("/terminar", timeout=60)
        self.r["final"] = f
        first = s["diag"].get("firstFix")
        ini = time.mktime(time.strptime(first[:19], "%Y-%m-%dT%H:%M:%S")) if first else self.t0
        # O relógio e o fuso do emulador podem diferir: usa o começo do treino medido aqui se destoar.
        if abs(ini - self.t0) > 120:
            ini = self.t0
        certo = self.c.em(t1) - self.c.em(ini)
        dist, tempo = f["distancia"] or 0, f["movimento"] or 0
        dur = t1 - self.t0
        self.mede("distancia_corrida_m", round(certo, 1))
        self.mede("distancia_gravada_m", round(dist, 1))
        self.mede("tempo_corrido_s", round(dur, 1))
        self.mede("tempo_gravado_s", tempo)
        self.ok("distância certa", abs(dist - certo) <= max(folga, certo * tolera), f"{dist:.0f} de {certo:.0f} m")
        self.ok("tempo certo", abs(tempo - dur) <= max(6, dur * 0.02), f"{tempo} de {dur:.0f} s")
        d = s["diag"]
        cob = d["covered"] / d["runSec"] if d["runSec"] else 0
        self.mede("cobertura", round(cob, 3))
        self.mede("maior_falha_s", round(d["longestGap"], 1))
        self.ok("sem erros no app", not s["erros"], s["erros"][:2])
        off = self.ate(lambda: not self.servico(), 15)
        self.ok("GPS desligado no fim", off is not None, f"em {off} s")
        return f

    def servico(self):
        s = sh(f"dumpsys activity services {PKG}/.TrackService")
        return "ServiceRecord" in s

    def grava(self):
        self.c.fim = True
        try:
            self.r["falas"] = [{"at": a, "texto": t} for a, t in sorted(self.falas)]
            self.r["tocadas"] = [{"at": a, "texto": t, "ok": v} for (a, t), v in sorted(self.toques.items())]
            linhas = self.caixa()
            open(f"{OUT}/caixa.log", "w").write("\n".join(linhas))
            self.r["eventos"] = [l for l in linhas if l.startswith("E,")][-80:]
            open(f"{OUT}/logcat.txt", "w").write(adb("logcat", "-d", "-v", "time", timeout=120))
            open(f"{OUT}/servicos.txt", "w").write(sh(f"dumpsys activity services {PKG}"))
            open(f"{OUT}/notificacoes.txt", "w").write(sh("dumpsys notification --noredact"))
            open(f"{OUT}/alarmes.txt", "w").write(sh(f"dumpsys alarm | grep -A12 {PKG}"))
        except Exception:
            traceback.print_exc()
        self.r["passou"] = all(c["ok"] for c in self.r["conferencias"])
        json.dump(self.r, open(f"{OUT}/resultado.json", "w"), ensure_ascii=False, indent=1)

    def voz(self, trecho, tocou=True):
        t = [k for k in self.falas if trecho in k[1]]
        self.ok(f"falou: {trecho}", t, t[:1])
        if tocou and t:
            p = [v for k, v in self.toques.items() if trecho in k[1]]
            self.ok(f"a voz tocou: {trecho}", p and p[0], p)

    # ---------------------------------------------------------------- cenários
    def tela(self):
        """Tela apagada por 6 minutos, com o celular fora da tomada."""
        self.prepara()
        self.comeca(20)
        self.apaga()
        self.espera(200)
        sh("dumpsys deviceidle force-idle light")
        self.espera(100)
        sh("dumpsys deviceidle unforce")
        self.espera(60)
        s = self.situ(tries=5)
        self.ok("o app não foi encerrado", s and str(s["pid"]) == self.p0, s and s["pid"])
        self.ok("GPS quase o tempo todo", s and s["diag"]["covered"] / s["diag"]["runSec"] > self.gps_minimo(), s and (s["diag"]["covered"], s["diag"]["runSec"]))
        self.voz("1 quilômetro.")
        self.mede("batida", self.batida())
        self.acende()
        self.foto("tela-acesa")
        self.termina()

    def gps_minimo(self):
        """O GPS do emulador do Android 14 pula uma posição em cada quatro ou cinco."""
        return 0.98 if sh("getprop ro.build.version.sdk") == "31" else 0.7

    def recentes(self):
        """Fecha o app na lista de recentes: a gravação e a voz continuam."""
        self.prepara()
        self.comeca(30)
        sh("input keyevent 3")
        time.sleep(2)
        t = self.arrasta()
        time.sleep(2)
        self.ok("a tarefa sumiu dos recentes", t and self.tarefa() is None, self.tarefa())
        self.foto("sem-tarefa")
        self.apaga()
        self.espera(330)
        s = self.situ(tries=5)
        self.ok("o app seguiu vivo, sem tela", s and str(s["pid"]) == self.p0, s and (s["pid"], s["vida"]))
        self.voz("1 quilômetro.")
        self.acende()
        self.abre()
        time.sleep(6)
        self.foto("reaberto")
        s = self.situ(tries=5)
        self.ok("ao abrir, é o mesmo treino", s and str(s["pid"]) == self.p0 and s["estado"] == "running" and s["vida"] == "resumed", s and (s["pid"], s["estado"], s["vida"]))
        self.ok("a tela veio nova, já no treino", s and s["mostraTreino"] and s["voltouSozinho"], s and (s["mostraTreino"], s["voltouSozinho"]))
        self.termina()

    def mata_app(self):
        """O Android encerra o app (não o gravador), com a tela apagada, três vezes."""
        self.prepara()
        self.comeca(30, meta=900)
        sh("input keyevent 3")
        self.apaga()
        voltas = []
        for i, dormir in enumerate((60, 90, 170)):
            velho = self.pid()
            sh(f"kill -9 {velho}")
            n = self.ate(lambda: (self.situ() or {}).get("estado") == "running" and self.pid() != velho, 90)
            voltas.append(n)
            self.ok(f"queda {i + 1}: o app voltou sozinho", n is not None, f"em {n} s")
            self.ok(f"queda {i + 1}: o gravador nem percebeu", self.pid(":gps") == self.g0, self.pid(":gps"))
            self.espera(dormir)
        self.mede("app_volta_s", voltas)
        s = self.situ(tries=5)
        self.ok("sem tela nenhuma", s and not s["tela"], s and (s["tela"], s["vida"]))
        self.ok("mais de 98% do tempo com GPS", s and s["diag"]["covered"] / s["diag"]["runSec"] > 0.98, s and (s["diag"]["covered"], s["diag"]["runSec"]))
        self.voz("Meta atingida!")
        self.voz("1 quilômetro.")
        self.volta_a_tela()
        self.termina()

    def volta_a_tela(self):
        """Abre o app e confere que ele mostra o treino."""
        self.acende()
        self.abre()
        m = self.ate(lambda: (self.situ() or {}).get("mostraTreino"), 40, 1)
        self.ok("ao abrir, aparece o treino", m is not None, f"em {m} s")
        # Várias fotos: por software, o emulador leva segundos para desenhar uma tela nova.
        for i, s in enumerate((3, 6, 8)):
            time.sleep(s)
            self.situ()
            self.foto(f"reaberto-{i + 1}")

    def arvore(self):
        """O que está na tela. Fecha antes o "não está respondendo" do próprio emulador."""
        x = ""
        for _ in range(4):
            # Apaga a anterior: se a tela não para quieta o Android não tira outra, e a velha enganaria.
            sh("rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml")
            x = sh("cat /sdcard/u.xml").replace("\u00a0", " ").replace("&#160;", " ")
            m = "isn&apos;t responding" in x or "isn't responding" in x
            m = m and re.search(r'text="Close app"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', x)
            if not m:
                break
            a, b, c, d = map(int, m.groups())
            log("fechando o aviso do emulador:", re.findall(r'text="([^"]*responding)"', x))
            sh(f"input tap {(a + c) // 2} {(b + d) // 2}")
            time.sleep(2)
        return x

    def mata_gravador(self):
        """O gravador é encerrado; o app chama de volta."""
        self.prepara()
        self.comeca(30)
        sh("input keyevent 3")
        self.apaga()
        time.sleep(3)
        faltas = []
        for i in range(2):
            velho = self.pid(":gps")
            sh(f"kill -9 {velho}")
            n = self.ate(lambda: self.pid(":gps") not in (None, velho), 120)
            faltas.append(n)
            self.ok(f"queda {i + 1}: o gravador voltou", n is not None, f"em {n} s")
            a = (self.situ() or {}).get("pontos", 0)
            m = self.ate(lambda: (self.situ() or {}).get("pontos", 0) > a + 2, 60)
            self.ok(f"queda {i + 1}: o GPS voltou junto", m is not None, f"em {m} s")
            self.espera(60)
        self.mede("gravador_volta_s", faltas)
        s = self.situ(tries=5)
        self.ok("o app não caiu junto", s and str(s["pid"]) == self.p0, s and s["pid"])
        self.acende()
        self.abre()
        time.sleep(4)
        self.termina()

    def mata_tudo(self, **k):
        """App e gravador encerrados ao mesmo tempo, com a tela apagada."""
        self.prepara(**k)
        self.comeca(40)
        sh("input keyevent 3")
        time.sleep(1)
        self.arrasta()
        self.apaga()
        time.sleep(4)
        a, g = self.pid(), self.pid(":gps")
        x0 = self.c.x
        sh(f"kill -9 {a} {g}")
        n = self.ate(lambda: self.pid(":gps") not in (None, g), 150)
        m = self.ate(lambda: (self.situ() or {}).get("estado") == "running", 90)
        self.mede("tudo_volta_s", [n, m])
        self.ok("o gravador voltou sozinho", n is not None, f"em {n} s")
        self.ok("o app voltou sozinho", m is not None, f"mais {m} s")
        p = (self.situ() or {}).get("pontos", 0)
        m = self.ate(lambda: (self.situ() or {}).get("pontos", 0) > p + 3, 90)
        self.ok("o GPS voltou a chegar com a tela apagada", m is not None, f"em {m} s")
        self.mede("metros_corridos_na_queda", round(self.c.x - x0))
        self.espera(90)
        self.volta_a_tela()
        self.termina(folga=20)

    def sem_tempo_todo(self):
        """O mesmo, sem a permissão "o tempo todo"."""
        self.mata_tudo(tempo_todo=False)

    def reinicia(self):
        """O celular reinicia no meio do treino."""
        self.prepara()
        self.comeca(60)
        self.apaga()
        t = time.time()
        adb("reboot")
        time.sleep(8)
        adb("wait-for-device", timeout=240)
        self.ate(lambda: sh("getprop sys.boot_completed") == "1", 240, 1)
        ligado = time.time() - t
        self.raiz()
        n = self.ate(lambda: self.pid(":gps") is not None, 180, 1)
        volta = time.time() - t
        self.mede("ligou_s", round(ligado))
        self.mede("gravador_voltou_s_depois_do_reinicio", round(volta))
        self.ok("o gravador voltou depois de reiniciar", n is not None, f"{volta:.0f} s ao todo, {n} s depois de ligar")
        m = self.ate(lambda: (self.situ() or {}).get("estado") == "running", 120, 1)
        self.ok("o app voltou sozinho", m is not None, f"mais {m} s")
        p = (self.situ() or {}).get("pontos", 0)
        m = self.ate(lambda: (self.situ() or {}).get("pontos", 0) > p + 3, 120)
        self.ok("o GPS voltou a chegar", m is not None, f"em {m} s")
        self.fora = time.time() - t
        self.espera(60)
        self.volta_a_tela()
        s = self.situ(tries=10)
        self.ok("ao abrir, é o mesmo treino", s and s["estado"] == "running" and s["voltouSozinho"], s and (s["estado"], s["distancia"]))
        # Com mais de 3 min fora do ar o trecho sai da conta; a distância certa muda.
        self.mede("fora_do_ar_s", round(self.fora))
        if self.fora < 170:
            self.termina(folga=30)
        else:
            self.sem_o_buraco()

    def reinicia_sem_tempo_todo(self):
        """Reinicia sem a permissão "o tempo todo": o GPS só pode voltar com um toque."""
        self.prepara(tempo_todo=False)
        self.comeca(60)
        self.apaga()
        adb("reboot")
        time.sleep(8)
        adb("wait-for-device", timeout=240)
        self.ate(lambda: sh("getprop sys.boot_completed") == "1", 240, 1)
        self.raiz()
        n = self.ate(lambda: self.pid(":gps") is not None, 180, 1)
        self.ok("o gravador voltou depois de reiniciar", n is not None, f"em {n} s")
        m = self.ate(lambda: "O GPS do treino parou" in sh("dumpsys notification --noredact"), 60, 2)
        self.ok("avisou que precisa de um toque", m is not None, f"em {m} s")
        self.ok("e o gravador não ficou caindo", self.pid(":gps") is not None, len([e for e in self.eventos() if e[2] == "religado"]))
        p = (self.situ(tries=10) or {}).get("pontos", 0)
        self.acende()
        self.abre()
        m = self.ate(lambda: (self.situ() or {}).get("pontos", 0) > p + 3, 60)
        self.ok("ao abrir o app, o GPS voltou", m is not None, f"em {m} s")
        time.sleep(5)
        self.ok("o aviso saiu", "O GPS do treino parou" not in sh("dumpsys notification --noredact"))
        self.espera(20)
        self.sem_o_buraco()

    def sem_o_buraco(self):
        f = api("/terminar", timeout=60)
        self.r["final"] = f
        ev = self.eventos()
        self.ok("terminou com o que foi gravado", f and f["distancia"] > 0, f and (f["distancia"], f["movimento"], len(ev)))
        ritmo = f["movimento"] / max(1, f["distancia"]) * 1000
        self.ok("ritmo certo, sem o trecho fora do ar", abs(ritmo - 333) < 20, f"{ritmo:.0f} s/km")

    def acordado(self):
        return "Awake" in sh("dumpsys power | grep mWakefulness=")

    def ritmo(self, seg):
        """Posições que serviram, por segundo, nos próximos [seg] segundos."""
        a = [l for l in self.caixa() if l.startswith("F,") and ",reserva," not in l]
        self.situ()
        time.sleep(seg)
        b = [l for l in self.caixa() if l.startswith("F,") and ",reserva," not in l]
        return round((len(b) - len(a)) / seg, 2)

    def batida(self):
        """A última batida: sinal, medidas brutas, cochilos, degrau, sono e modo bolso."""
        b = [l.split(",") for l in self.caixa() if l.startswith("B,")]
        return dict(zip(("sinal", "medidas", "cochilos", "degrau", "sono_ms", "bolso"), map(int, b[-1][12:18]))) if b else {}

    def economia(self):
        """Economia de bateria num modo que desliga o GPS com a tela apagada: entra o modo bolso."""
        self.prepara()
        sh("settings put global battery_saver_constants location_mode=1,gps_mode=1")
        self.comeca(30)
        self.mede("sensor_de_proximidade", sh("dumpsys sensorservice | grep -i -m1 proximity"))
        sh("settings put global low_power 1")
        time.sleep(3)
        c = api("/celular")
        log("celular com economia:", c, sh("dumpsys power | grep -i -E 'mIsPowerSaveMode|location_mode|LocationPowerSaveMode' | head -5"))
        self.ok("a conferência antes da largada acusa", c and c["Economia de bateria"] is False, c)
        self.apaga()
        self.escuro = False  # a tela vai acender de propósito
        time.sleep(4)
        self.ok("a economia cortou o GPS", self.ritmo(4) == 0)
        n = self.ate(self.acordado, 40)
        self.ok("o gravador acendeu a tela", n is not None, f"em {n} s")
        m = self.ate(lambda: self.ritmo(3) >= 0.6, 40)
        self.ok("o GPS voltou, com a economia ainda ligada", m is not None, f"em {m} s")
        self.espera(12)
        self.voz("O celular desligou o GPS com a tela apagada.")
        s = self.situ(tries=3)
        self.ok("o app sabe por que a tela está acesa", s and s["bolso"], s and s["aviso"])
        self.foto("bolso")
        # Aperta o botão de novo: ela volta logo, porque agora já se sabe.
        self.apaga()
        self.escuro = False
        n = self.ate(self.acordado, 15)
        self.ok("apagada pelo botão, a tela volta logo", n is not None, f"em {n} s")
        self.espera(20)
        self.mede("ritmo_no_modo_bolso", self.ritmo(10))
        # Sem a economia, a tela pode apagar e o GPS fica.
        sh("settings put global low_power 0")
        time.sleep(4)
        self.apaga()
        self.escuro = False
        time.sleep(12)
        self.ok("economia desligada: a tela fica apagada", not self.acordado())
        r = self.ritmo(10)
        self.ok("e o GPS continua", r >= 0.6, r)
        self.acende()
        self.termina(folga=40)

    def lento(self):
        """O Android segura quatro de cada cinco posições: o gravador lê direto do chip."""
        self.prepara()
        self.comeca(30)
        self.apaga()
        self.espera(10)
        self.mede("batida_normal", self.batida())
        self.mede("ritmo_normal", self.ritmo(10))
        e = self.caixa() and self.arq.rsplit("/", 1)[0] + "/estado.json"
        antes = sh(f"cat {e}")
        ensaio = json.dumps({**json.loads(antes), "ensaio": 5}, ensure_ascii=False)
        sh(f"echo '{ensaio}' > {e}")
        time.sleep(18)
        self.mede("ritmo_segurado", self.ritmo(10))
        m = self.ate(lambda: any(x[2] == "lento" for x in self.eventos()), 40, 2)
        self.ok("percebeu o GPS lento", m is not None, f"em {m} s")
        m = self.ate(lambda: any(x[2] == "chip" for x in self.eventos()), 60, 2)
        self.ok("passou a ler o chip", m is not None, f"em {m} s")
        time.sleep(5)
        r = self.ritmo(20)
        self.mede("ritmo_lendo_o_chip", r)
        self.ok("de volta a uma posição por segundo", r >= 0.8, r)
        chip = [l for l in self.caixa() if ",chip," in l]
        log("texto do chip:", [l for l in self.caixa() if ",nmea," in l])
        self.ok("posições vindas do chip", len(chip) > 10, chip[-1:])
        sh(f"echo '{antes}' > {e}")
        self.espera(100)
        ev = [x[2:] for x in self.eventos()]
        self.ok("voltou ao normal e largou o chip", any(x[0] == "ritmo" for x in ev) and any("desligada" in x[1] for x in ev), ev[-4:])
        self.ok("sem nenhuma queda", self.pid(":gps") == self.g0, self.pid(":gps"))
        self.acende()
        self.termina()

    def localizacao(self):
        """A localização do celular é desligada e ligada de novo."""
        self.prepara()
        self.comeca(30)
        self.apaga()
        sh("cmd location set-location-enabled false")
        self.espera(40)
        self.voz("A localização do celular foi desligada.", tocou=False)
        s = self.situ(tries=3)
        self.ok("mostra a causa na tela", s and "localização" in (s["aviso"] or "").lower(), s and s["aviso"])
        sh("cmd location set-location-enabled true")
        p = (self.situ() or {}).get("pontos", 0)
        m = self.ate(lambda: (self.situ() or {}).get("pontos", 0) > p + 3, 60)
        self.ok("o GPS voltou", m is not None, f"em {m} s")
        self.espera(30)
        self.acende()
        self.termina(folga=25)

    def interrompido(self):
        """Encerrado à força (nem o Android religa): abrir o app continua o treino."""
        self.prepara()
        self.comeca(60, volta=100)
        sh(f"am force-stop {PKG}")
        time.sleep(20)
        self.ok("nada voltou sozinho", self.pid() is None and self.pid(":gps") is None)
        self.abre()
        m = self.ate(lambda: (self.situ() or {}).get("estado") == "running", 40)
        self.ok("ao abrir, o treino continuou sem perguntar", m is not None, f"em {m} s")
        self.volta_a_tela()
        self.espera(40)
        # De novo, agora fingindo que ficou parado por meia hora.
        sh(f"am force-stop {PKG}")
        antes = api("/situacao")
        self.caixa()
        sh(f"touch -d '@{int(time.time()) - 1800}' {self.arq}")
        self.abre()
        s = self.situ(tries=40, wait=1)
        time.sleep(6)
        self.arvore()
        self.foto("pergunta")
        self.ok("parado há meia hora: pergunta em vez de gravar", s and s["estado"] == "idle" and not self.servico(), s and s["estado"])
        self.toca("Salvar como está")
        time.sleep(5)
        self.foto("salvo")
        a = api("/atividades") or []
        log("atividades", a, antes)
        self.ok("treino salvo", len(a) == 1 and a[0]["status"] == "concluida" and a[0]["distancia"] > 250, a)
        self.ok("GPS desligado", not self.servico())

    def toca(self, texto):
        """Toca num botão pelo texto."""
        ate = time.time() + 90
        while time.time() < ate:
            x = self.arvore()
            m = re.search(r'(?:text|content-desc)="' + re.escape(texto) + r'"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', x)
            if m:
                a, b, c, d = map(int, m.groups())
                sh(f"input tap {(a + c) // 2} {(b + d) // 2}")
                return True
            time.sleep(2)
        self.ok(f"achou o botão {texto}", False)
        return False

    def teste(self):
        """O teste da tela apagada que fica no Perfil, em 2 minutos."""
        self.prepara()
        self.ok("gravador ligou", (api("/teste", min=2) or {}).get("arquivo"))
        time.sleep(1)
        sh("input keyevent 3")
        self.apaga()
        time.sleep(8)
        self.apaga()  # o assistente do Google costuma acender a tela logo depois do início
        m = self.ate(lambda: (api("/gravador") or {}).get("ligado") is False, 160, 2)
        m = m and m + 9
        self.ok("desligou sozinho na hora marcada", m is not None and 105 < m < 140, f"{m} s")
        v = api("/veredito", tries=3)
        self.mede("veredito", v)
        self.ok("passou, com as posições do satélite contadas", v and v["v"] == "perfect" and v["sat"] >= 112 and v["other"] == 0, v)
        n = sh("dumpsys notification --noredact")
        self.ok("avisou que terminou", "Teste concluído" in n)
        self.acende()
        sh("cmd statusbar expand-notifications")
        time.sleep(3)
        self.foto("aviso")
        self.toca("Teste concluído")
        time.sleep(6)
        self.foto("resultado")

    def tela_do_teste(self):
        """Do jeito que a pessoa faz: Perfil, tela apagada, permissões, teste de verdade."""
        self.prepara(tempo_todo=False, bateria=False)
        self.toca_parte("Perfil", "")
        time.sleep(2)
        self.rola_ate("Gravação com a tela apagada")
        self.foto("perfil")
        self.toca_parte("Gravação com a tela apagada")
        time.sleep(3)
        self.foto("tela-do-teste")
        self.rola_ate("Localização o tempo todo")
        self.foto("ajustes")
        # O "Permitir" da localização é o último da lista.
        self.toca_parte("Permitir", ultimo=True)
        time.sleep(4)
        self.foto("permissao")
        x = self.arvore()
        self.ok("abriu a permissão do Android", "permission" in x and re.search("Allow all the time|Permitir o tempo todo", x), re.findall(r'package="([^"]+)"', x)[:1])
        self.toca_parte("all the time")
        time.sleep(1)
        sh("input keyevent 4")
        time.sleep(3)
        c = api("/celular", tries=5)
        self.ok("ficou liberada", c and c["Localização o tempo todo"], c)
        self.foto("liberada")

    def largada(self):
        """Do jeito que a pessoa faz: Correr, Iniciar, a conferência e a contagem."""
        self.prepara(tempo_todo=False, bateria=False)
        self.toca_parte("Correr")
        time.sleep(8)
        self.foto("correr")
        self.toca_parte("Iniciar corrida")
        time.sleep(3)
        self.foto("folha")
        self.toca_parte("Permitir")
        time.sleep(3)
        self.foto("bateria")
        self.ok("abriu o pedido de bateria do Android", "background" in self.arvore().lower())
        self.toca("Allow")
        time.sleep(3)
        c = api("/celular", tries=5)
        self.ok("bateria liberada", c and c["Bateria sem restrição"], c)
        self.foto("folha-2")
        self.toca("Iniciar")
        m = self.ate(lambda: (self.situ() or {}).get("estado") == "running", 40)
        self.ok("a corrida começou", m is not None, f"em {m} s")
        self.t0 = time.time() - (m and 0.5 or 0)
        self.espera(60)
        self.foto("correndo")
        self.termina(folga=20)

    def salto(self):
        """O GPS começa em outro lugar e, no meio, muda de lugar duas vezes; o app cai bem na hora."""
        self.prepara()
        self.c.fora = 120
        api("/comecar", tries=2, timeout=30)
        self.t0 = time.time()
        raw = lambda: ((self.situ() or {}).get("diag") or {}).get("raw", 0)
        n = self.ate(lambda: raw() >= 1, 90, passo=0.2)
        self.c.fora = 0
        self.ok("a primeira posição chegou de outro lugar", n is not None, f"em {n} s")
        n = self.ate(lambda: (self.situ() or {}).get("pontos", 0) >= 3, 60)
        self.ok("o treino engatou no lugar certo", n is not None, f"em {n} s")
        self.g0 = self.pid(":gps")
        self.espera(60)
        self.c.fora = 70
        time.sleep(2.5)
        velho = self.pid()
        sh(f"kill -9 {velho}")
        n = self.ate(lambda: (self.situ() or {}).get("estado") == "running" and self.pid() != velho, 90)
        self.ok("o app voltou sozinho no meio do salto", n is not None, f"em {n} s")
        self.espera(60)
        self.c.fora = 0
        self.espera(60)
        d = (self.situ(tries=5) or {}).get("diag") or {}
        self.mede("saltos", (d.get("jumps"), d.get("moved"), d.get("bridged")))
        self.ok("o começo errado saiu", d.get("jumps", 0) >= 1 or d.get("moved", 0) >= 3, [e for e in d.get("events", []) if "começo" in e or "Largada" in e or "lugar" in e])
        self.ok("as duas mudanças foram percebidas", d.get("moved", 0) >= 2, d.get("moved"))
        # Sem tela, o app some assim que o treino acaba: abre antes de terminar.
        self.volta_a_tela()
        self.termina(folga=15)

    def memoria(self):
        """MB do app no Android (PSS total)."""
        m = re.search(r"TOTAL(?: PSS:)?\s+(\d+)", sh(f"dumpsys meminfo {PKG}", timeout=60))
        return m and int(m.group(1)) // 1024

    def paisagens(self):
        """As paisagens abrem, fecham durante o treino e voltam depois dele."""
        self.prepara()
        # Aqui as animações ficam ligadas: é a água e as aves que interessam.
        for a in ("transition_animation_scale", "animator_duration_scale"):
            sh(f"settings put global {a} 1")
        sh(f"am force-stop {PKG}")
        self.abre()
        self.situ(tries=60, wait=1)
        time.sleep(12)
        self.foto("inicio")
        p = api("/paisagens", tries=5) or {}
        self.mede("paisagens_no_inicio", p)
        self.mede("memoria_no_inicio_mb", self.memoria())
        self.ok("paisagem aberta e água viva", p.get("mb", 0) > 15 and p.get("agua"), p)
        sh("input tap 860 760")
        time.sleep(1.6)
        self.foto("revoada")
        self.toca_parte("Correr")
        time.sleep(6)
        # Sem sinal, "Iniciar" pergunta antes: espera o GPS ficar bom.
        self.mede("gps_bom_s", self.ate(lambda: re.search("GPS (ótimo|bom)", self.arvore()), 90, 2))
        self.foto("correr")
        self.mede("memoria_no_correr_mb", self.memoria())
        self.toca_parte("Iniciar corrida")
        time.sleep(2)
        self.foto("contagem")
        m = self.ate(lambda: (self.situ() or {}).get("estado") == "running", 40)
        self.ok("a corrida começou", m is not None, f"em {m} s")
        self.t0 = time.time() - (m and 0.5 or 0)
        self.espera(25)
        self.foto("correndo")
        p = api("/paisagens", tries=5) or {}
        self.mede("paisagens_no_treino", p)
        self.mede("memoria_no_treino_mb", self.memoria())
        self.ok("paisagens fechadas durante o treino", p.get("descansando") and p.get("mb", 99) < 15, p)
        sh("input keyevent 3")
        self.espera(20)
        self.mede("memoria_ao_fundo_mb", self.memoria())
        self.abre()
        time.sleep(3)
        p = api("/paisagens", tries=5) or {}
        self.ok("continuam fechadas ao voltar para o treino", p.get("descansando"), p)
        self.termina(folga=20)
        sh("input keyevent 4")
        time.sleep(6)
        self.foto("volta")
        p = api("/paisagens", tries=5) or {}
        self.mede("paisagens_na_volta", p)
        self.ok("paisagem de volta depois do treino", not p.get("descansando") and p.get("mb", 0) > 15, p)

    def vidro(self):
        """O vidro numa tela como a do celular de verdade (720 x 1520, três botões): fotos, custo dos quadros e a luz que segue a mão."""
        sh("wm size 720x1520")
        sh("wm density 320")
        sh("cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.threebutton")
        self.prepara()
        for a in ("transition_animation_scale", "animator_duration_scale"):
            sh(f"settings put global {a} 1")
        sh(f"am force-stop {PKG}")

        def muda(b):
            agora = int(time.time() * 1000)
            for i in range(70):
                km, n = 4 + (i * 37 % 80) / 10, int((4 + (i * 37 % 80) / 10) * (300 + i * 13 % 60))
                ini = agora - (i * 3 + 1) * 86400000
                forma = ";".join(f"{-22.8 + 0.004 * math.sin(k / 6):.5f},{-45.19 + 0.006 * math.cos(k / 6 + i):.5f}" for k in range(38))
                b.execute("INSERT INTO activities (start, end_time, moving_sec, elapsed_sec, distance_m, type, source, status, preview) VALUES (?,?,?,?,?,?,?,?,?)",
                          (ini, ini + n * 1000, n, n, km * 1000, "Corrida livre", "gravada", "concluida", forma))

        self.banco(muda)
        self.abre()
        self.situ(tries=60, wait=1)
        time.sleep(14)

        def trecho(nome, rola):
            api("/quadros", tries=3)
            if rola:
                for _ in range(3):
                    sh("input swipe 360 1050 360 350 350")
                    time.sleep(0.5)
                for _ in range(3):
                    sh("input swipe 360 400 360 1100 350")
                    time.sleep(0.5)
            else:
                time.sleep(5)
            self.mede(nome, api("/quadros", tries=3))
            self.foto(nome)

        # Duas voltas, para o cansaço do emulador pesar igual nos dois.
        for qual, fim in (("translucido", ""), ("fosco", "-fosco"), ("translucido", "-2"), ("fosco", "-fosco-2")):
            api("/vidro", qual=qual)
            self.toca_parte("Início")
            time.sleep(5)
            trecho("inicio" + fim, False)
            trecho("inicio-rolando" + fim, True)
            for aba, nome in (("Histórico", "historico"), ("Evolução", "evolucao"), ("Perfil", "perfil")):
                self.toca_parte(aba)
                time.sleep(3)
                trecho(nome + fim, True)
            self.toca_parte("Correr", ultimo=True)
            time.sleep(4)
            trecho("correr" + fim, False)
        meio = lambda n: min((self.r["medidas"].get(n + v) or {}).get("desenhaMeio") or 1e9 for v in ("", "-2"))
        self.mede("custo_do_translucido", {n: [round(meio(n)), round(meio(n + "-fosco")), round(meio(n) / meio(n + "-fosco"), 2)] for n in ("inicio", "inicio-rolando", "historico", "evolucao", "perfil", "correr")})
        api("/vidro", qual="translucido")
        self.toca_parte("Perfil")
        time.sleep(3)
        sh("input swipe 360 1050 360 350 350")
        time.sleep(1)
        ouve = lambda: [l.strip()[:150] for l in sh("dumpsys sensorservice", timeout=60).splitlines() if PKG in l][:6]
        self.mede("sensores_na_frente", ouve())
        for nome, v in (("reto", "0:9.8:0"), ("inclinado", "5:8:3")):
            adb("emu", "sensor", "set", "acceleration", v)
            time.sleep(0.5)
            q = api("/quadros", tries=3) or {}
            self.foto("luz-" + nome)
            self.mede("luz_" + nome, q.get("luz"))
        luz = self.r["medidas"].get("luz_inclinado") or [0, 0]
        self.ok("a luz segue a mão", abs(luz[0]) + abs(luz[1]) > 0.1, luz)
        sh("input keyevent 3")
        time.sleep(3)
        self.mede("sensores_ao_fundo", ouve())
        self.abre()
        time.sleep(3)
        self.ok("sem erros", not (self.situ() or {}).get("erros"), (self.situ() or {}).get("erros"))

    def lugares(self):
        """Os lugares da tela Correr numa tela como a do celular de verdade: fotos de dia e de noite, custo dos quadros e memória; depois a escolha tocada na tela, guardada, e uma corrida que começa ali."""
        sh("wm size 720x1520")
        sh("wm density 320")
        sh("cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.threebutton")
        self.prepara()
        for a in ("transition_animation_scale", "animator_duration_scale"):
            sh(f"settings put global {a} 1")
        sh(f"am force-stop {PKG}")
        self.abre()
        self.situ(tries=60, wait=1)
        time.sleep(12)
        self.toca_parte("Correr", ultimo=True)
        time.sleep(5)
        todos = ("lago", "parque", "serra", "cachoeira", "cascata", "patos", "praia", "lavanda", "cerejeiras", "estrada", "litoral", "girassois")
        custo, mb = {n: [] for n in todos}, []
        for luz in ("dia", "noite"):
            for n in todos:
                api("/lugar", tries=3, qual=n, luz=luz)
                time.sleep(6)
                self.foto(f"{n}-{luz}-1")
                api("/quadros", tries=3)
                time.sleep(6)
                custo[n].append((api("/quadros", tries=3) or {}).get("desenhaMeio") or 1e9)
                self.foto(f"{n}-{luz}-2")
                p = api("/paisagens", tries=3) or {}
                mb.append(round(p.get("mb", 0), 1))
        velho = min(min(custo[n]) for n in ("lago", "parque", "estrada"))
        self.mede("desenho_ms", {n: [round(x) for x in v] for n, v in custo.items()})
        self.mede("custo_perto_dos_lagos", {n: round(min(v) / velho, 2) for n, v in custo.items()})
        self.mede("paisagens_mb", mb)
        self.mede("memoria_mb", self.memoria())
        self.ok("os movimentos e os patos abriram", p.get("vida") and p.get("patos"), p)
        self.ok("a memória não cresce de um lugar para o outro", max(mb) < 190, max(mb))
        # A escolha, tocada na tela.
        api("/lugar", tries=3, qual="lago", luz="por")
        time.sleep(4)
        self.toca_parte("Ajustes", ultimo=True)
        time.sleep(2)
        self.toca_parte("Ajustes da corrida")
        time.sleep(2)
        for _ in range(4):
            if re.search(r'"[^"]*Paisagem[^"]*"', self.arvore()):
                break
            sh("input swipe 360 1000 360 620 400")
            time.sleep(1)
        self.foto("ajustes")
        self.toca_parte("Paisagem", ultimo=True)
        time.sleep(4)
        self.foto("escolha-1")
        sh("input swipe 360 1150 360 500 500")
        time.sleep(3)
        self.foto("escolha-2")
        self.toca_parte("Lago dos patos")
        time.sleep(5)
        self.foto("escolhido")
        self.ok("a escolha valeu", (self.situ() or {}).get("lugar") == "patos", (self.situ() or {}).get("lugar"))
        sh(f"am force-stop {PKG}")
        self.abre()
        s = self.situ(tries=60, wait=1)
        self.ok("a escolha ficou guardada", s and s["lugar"] == "patos", s and s["lugar"])
        time.sleep(10)
        self.toca_parte("Correr", ultimo=True)
        time.sleep(6)
        self.mede("gps_bom_s", self.ate(lambda: re.search("GPS (ótimo|bom)", self.arvore()), 90, 2))
        self.foto("reaberto")
        self.toca_parte("Iniciar corrida")
        time.sleep(2)
        self.foto("contagem")
        m = self.ate(lambda: (self.situ() or {}).get("estado") == "running", 40)
        self.ok("a corrida começou", m is not None, f"em {m} s")
        self.t0 = time.time() - (m and 0.5 or 0)
        self.espera(25)
        p = api("/paisagens", tries=5) or {}
        self.ok("paisagens fechadas durante o treino", p.get("descansando") and p.get("mb", 99) < 15, p)
        self.termina(folga=20)
        sh("input keyevent 4")
        time.sleep(7)
        self.foto("volta")
        p = api("/paisagens", tries=5) or {}
        self.ok("paisagem de volta depois do treino", not p.get("descansando") and p.get("mb", 0) > 15, p)
        self.ok("sem erros", not (self.situ() or {}).get("erros"), (self.situ() or {}).get("erros"))

    def verde(self):
        """A chave do verde-limão tocada de verdade: a cor que se espalha, o custo dela, se a escolha fica guardada e se o widget da tela inicial acompanha."""
        sh("wm size 720x1520")
        sh("wm density 320")
        self.prepara()
        for a in ("transition_animation_scale", "animator_duration_scale"):
            sh(f"settings put global {a} 1")
        sh(f"am force-stop {PKG}")

        def muda(b):
            agora = int(time.time() * 1000)
            for i in range(24):
                km, n = 3 + (i * 37 % 60) / 10, int((3 + (i * 37 % 60) / 10) * 320)
                ini = agora - (i * 2) * 86400000 - 5400000
                b.execute("INSERT INTO activities (start, end_time, moving_sec, elapsed_sec, distance_m, type, source, status) VALUES (?,?,?,?,?,?,?,?)",
                          (ini, ini + n * 1000, n, n, km * 1000, "Corrida livre", "gravada", "concluida"))

        self.banco(muda)
        self.abre()
        self.situ(tries=60, wait=1)
        time.sleep(10)
        menta, limao = bytes((0x3D, 0xE0, 0xAE, 255)), bytes((0xB4, 0xFF, 0x52, 255))

        def crua():
            return subprocess.run(["adb", "exec-out", "screencap"], capture_output=True, timeout=30).stdout

        def acha():
            """Meio da linha da chave na tela do Perfil."""
            for _ in range(10):
                m = re.search(r'(?:text|content-desc)="Verde-limão[^"]*"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', self.arvore())
                if m and int(m.group(4)) < 1240 and int(m.group(4)) - int(m.group(2)) > 60:
                    a, b, c, d = map(int, m.groups())
                    return (a + c) // 2, (b + d) // 2
                sh("input swipe 360 1000 360 620 500")
                time.sleep(1.2)
            return None

        def widget(nome, cor, outra):
            time.sleep(2)
            sh(f"am start -n {PKG}/.VitrineDoWidget")
            time.sleep(3)
            t = crua()
            self.foto("widget-" + nome)
            self.ok(f"widget no verde {nome}", t.count(cor) > 400 and t.count(outra) < 40, f"{t.count(cor)} pontos nele, {t.count(outra)} no outro")
            sh("input keyevent 4")
            time.sleep(1.5)

        self.toca_parte("Perfil")
        time.sleep(3)
        p = acha()
        self.ok("achou a chave", p)
        if not p:
            return
        self.ok("começa na menta", self.situ()["verde"] == "menta")
        self.foto("0-antes")
        widget("menta", menta, limao)
        # A onda, seis vezes mais devagar, em quatro fotos.
        api("/lento", x=6)
        sh(f"input tap {p[0]} {p[1]}")
        for i in range(4):
            self.foto(f"1-onda-{i + 1}")
            time.sleep(0.5)
        time.sleep(4)
        api("/lento", x=1)
        self.ok("a chave ligou o limão", self.situ()["verde"] == "limao")
        self.foto("2-depois")
        widget("limao", limao, menta)
        # O custo da troca, no tempo certo, ao lado do da mesma tela rolando.
        api("/quadros", tries=3)
        for _ in range(2):
            sh("input swipe 360 900 360 860 600")
            sh("input swipe 360 860 360 900 600")
        self.mede("sem_trocar", api("/quadros", tries=3))
        custos = []
        for i in range(6):
            api("/quadros", tries=3)
            sh(f"input tap {p[0]} {p[1]}")
            time.sleep(1.3)
            custos.append(api("/quadros", tries=3))
        self.mede("trocas", custos)
        self.ok("trocou seis vezes e voltou ao limão", self.situ()["verde"] == "limao")
        # Dois toques seguidos, no meio da onda, e o vidro trocado por cima dela.
        api("/lento", x=4)
        sh(f"input tap {p[0]} {p[1]}; sleep 0.7; input tap {p[0]} {p[1]}")
        time.sleep(0.6)
        self.foto("2-dois-toques")
        api("/vidro", qual="fosco")
        time.sleep(0.8)
        self.foto("2-vidro-no-meio")
        time.sleep(3)
        api("/lento", x=1)
        self.ok("dois toques: voltou ao mesmo verde", self.situ()["verde"] == "limao")

        def clara():
            """Quanto da tela é papel claro (o fosco), de 0 a 1."""
            t = crua()[16:]
            passo = 4 * 997
            c = [t[i] > 200 and t[i + 1] > 200 and t[i + 2] > 190 for i in range(0, len(t) - 4, passo)]
            return sum(c) / max(1, len(c))

        # A tela de antes tem de sair de cima da nova, sempre.
        tempos = []
        for qual in ("fosco", "translucido", "fosco", "translucido"):
            api("/vidro", qual=qual)
            fosco = qual == "fosco"
            n = self.ate(lambda: (clara() > 0.35) == fosco, 40, passo=0.3)
            tempos.append((qual, n))
            time.sleep(1.5)
            self.ok(f"a troca para o {qual} terminou", n is not None and (clara() > 0.35) == fosco, f"em {n} s")
            self.foto("2-" + qual)
        self.mede("trocas_do_vidro", tempos)
        for aba in ("Início", "Histórico", "Evolução"):
            self.toca_parte(aba)
            time.sleep(3)
            self.foto("3-" + aba.lower().translate(str.maketrans("íóçã", "ioca")))
        sh(f"am force-stop {PKG}")
        self.abre()
        s = self.situ(tries=60, wait=1)
        self.ok("continua no limão depois de fechar", s and s["verde"] == "limao", s and s["verde"])
        time.sleep(5)
        self.foto("4-reaberto")
        self.ok("sem erros", not (self.situ() or {}).get("erros"), (self.situ() or {}).get("erros"))

    def banco(self, muda=None):
        """Lê o banco do app (parado). Com [muda], altera e devolve ao celular."""
        d, f = f"/data/data/{PKG}/databases", f"{OUT}/pace.db"
        for x in ("", "-wal", "-shm"):
            if os.path.exists(f + x):
                os.remove(f + x)
            adb("pull", f"{d}/pace.db{x}", f + x)
        b = sqlite3.connect(f)
        if muda:
            muda(b)
            b.commit()
            b.execute("PRAGMA wal_checkpoint(TRUNCATE)")
            b.close()
            adb("push", f, "/data/local/tmp/pace.db")
            dono = sh(f"stat -c %u:%g {d}")
            sh(f"rm -f {d}/pace.db-wal {d}/pace.db-shm {d}/pace.db-journal; cp /data/local/tmp/pace.db {d}/pace.db; chown {dono} {d}/pace.db; chmod 660 {d}/pace.db; restorecon {d}/pace.db")
            return None
        r = {
            "atividades": b.execute("SELECT id, status, round(distance_m), moving_sec, type FROM activities ORDER BY id").fetchall(),
            "pontos": b.execute("SELECT activity_id, count(*), round(sum(lat), 4), round(max(dist), 1) FROM points GROUP BY activity_id ORDER BY 1").fetchall(),
            "perfil": b.execute("SELECT value FROM kv WHERE key='profile'").fetchall(),
        }
        b.close()
        return r

    def atualiza(self):
        """O app publicado, com histórico e um treino que ficou aberto, recebe a versão nova por cima."""
        self.raiz()
        pasta = os.path.dirname(APK)
        log(adb("install", "-g", f"{pasta}/publicada.apk", timeout=300))
        versao = lambda: re.findall(r"versionCode=(\d+)", sh(f"dumpsys package {PKG}"))[:1]
        log("versão publicada", versao())
        sh(f"dumpsys deviceidle whitelist +{PKG}")
        sh("settings put system screen_off_timeout 600000")
        sh("locksettings set-disabled true")
        sh("settings put global hide_error_dialogs 1")
        for a in ("window_animation_scale", "transition_animation_scale", "animator_duration_scale"):
            sh(f"settings put global {a} 0")
        self.acende()
        self.abre()
        m = self.ate(lambda: "pace.db" in sh(f"ls /data/data/{PKG}/databases"), 40, 1)
        self.ok("a versão publicada abriu", m is not None, f"em {m} s")
        time.sleep(6)
        sh(f"am force-stop {PKG}")

        def muda(b):
            agora = int(time.time() * 1000)
            b.execute("INSERT OR REPLACE INTO kv VALUES ('profile', ?)", (json.dumps({"name": "Júlio", "level": "Iniciante", "weeklyGoalKm": 15.0}),))
            for dias, km, estado in ((9, 5.0, "concluida"), (4, 3.0, "concluida"), (2, 0.9, "em_andamento")):
                ini, n = agora - dias * 86400000, int(km * 330)
                fim = ini + n * 1000
                pronto = estado == "concluida"
                c = b.execute("INSERT INTO activities (start, end_time, moving_sec, elapsed_sec, distance_m, type, source, status) VALUES (?,?,?,?,?,?,?,?)",
                              (ini, fim if pronto else None, n if pronto else 0, n if pronto else 0, km * 1000 if pronto else 0, "Corrida livre", "gravada", estado))
                b.executemany("INSERT INTO points (activity_id, idx, t, lat, lon, alt, acc, speed, dist, mov, paused) VALUES (?,?,?,?,?,?,?,?,?,?,0)",
                              [(c.lastrowid, i, ini + i * 1000, -22.8 + i * 1000 / 330 / 111320, -45.19, 540.0, 5.0, 3.03, i * 1000 / 330, float(i)) for i in range(n)])

        self.banco(muda)
        self.abre()
        time.sleep(12)
        self.foto("publicada")
        sh(f"am force-stop {PKG}")
        antes = self.banco()
        log("antes", antes)
        sh("logcat -c")
        r = adb("install", "-r", f"{pasta}/nova.apk", timeout=300)
        self.ok("instalou por cima", "Success" in r, r[-160:])
        self.ok("é a versão nova", versao() == ["9999"], versao())
        self.abre()
        time.sleep(15)
        self.arvore()
        self.foto("nova")
        self.ok("abriu", self.pid() is not None, self.pid())
        self.ok("não ligou o GPS por conta do treino velho", not self.servico())
        self.toca_parte("Salvar como está")
        time.sleep(8)
        self.foto("nova-salvo")
        sh("input keyevent 4")  # salvar abre o resumo do treino
        time.sleep(2)
        self.toca_parte("Histórico")
        time.sleep(4)
        self.foto("nova-historico")
        quedas = [l for l in sh("logcat -d", timeout=120).splitlines() if "FATAL EXCEPTION" in l or (PKG in l and "has died" in l)]
        self.ok("sem quedas", not quedas, quedas[:3])
        sh(f"am force-stop {PKG}")
        depois = self.banco()
        log("depois", depois)
        self.ok("histórico inteiro", depois["atividades"][:2] == antes["atividades"][:2] and depois["pontos"][:2] == antes["pontos"][:2] and depois["perfil"] == antes["perfil"], depois["pontos"])
        a = depois["atividades"][2] if len(depois["atividades"]) == 3 else None
        self.ok("treino que ficou aberto foi salvo", a and a[1] == "concluida" and abs(a[2] - 900) < 60, a)

    def rola_ate(self, texto):
        for _ in range(8):
            m = re.search(re.escape(texto) + r'[^>]*bounds="\[\d+,(\d+)\]\[\d+,(\d+)\]"', self.arvore())
            if m and int(m.group(2)) < 2000 and int(m.group(2)) - int(m.group(1)) > 60:
                return True
            sh("input swipe 540 1500 540 900 500")
            time.sleep(1)
        self.ok(f"achou {texto}", False)
        return False

    def toca_parte(self, texto, fim=None, ultimo=False, espera=90):
        x, ate = "", time.time() + espera
        while time.time() < ate:
            x = self.arvore()
            m = re.findall(r'(?:text|content-desc)="[^"]*' + re.escape(texto) + r'[^"]*"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', x)
            if m:
                a, b, c, d = map(int, m[-1] if ultimo else m[0])
                sh(f"input tap {(a + c) // 2} {(b + d) // 2}")
                return True
            time.sleep(2)
        self.ok(f"achou {texto}", False)
        open(f"{OUT}/tela.xml", "w").write(x)
        return False


CENAS = ["tela", "recentes", "mata_app", "mata_gravador", "mata_tudo", "sem_tempo_todo", "reinicia", "economia", "lento", "localizacao", "reinicia_sem_tempo_todo", "interrompido", "teste", "tela_do_teste", "largada", "salto"]


def main():
    nome = sys.argv[1]
    os.makedirs(OUT, exist_ok=True)
    log("cenário", nome)
    c = Cena(nome)
    try:
        getattr(c, nome)()
    except Exception as e:
        traceback.print_exc()
        c.ok("rodou até o fim", False, repr(e))
    if c.c.surdo > 3 or re.search("not found|no devices|offline", adb("shell", "true")):
        log("o emulador caiu")
        os._exit(3)
    c.grava()
    print("PASSOU" if c.r["passou"] else "FALHOU")


if __name__ == "__main__":
    main()
