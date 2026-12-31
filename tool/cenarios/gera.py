"""Rende um cenário: python gera.py <cena> [--luz nome,nome] [--escala 1] [--amostras 96] [--saida pasta]"""
import argparse
import sys
import time

import cenas
import lugares
import estudio as E

a = argparse.ArgumentParser()
a.add_argument("cena")
a.add_argument("--luz", default=",".join(E.LUZES))
a.add_argument("--escala", type=float, default=1.0)
a.add_argument("--amostras", type=int, default=96)
a.add_argument("--det", type=float, default=1.0)
a.add_argument("--saida", default="exr")
a.add_argument("--janela", default="")
o = a.parse_args(sys.argv[1:])

t = time.time()
E.limpa()
L = {**cenas.CENAS, **lugares.LUGARES}[o.cena](o.det)
print(f"{o.cena}: montado em {time.time() - t:.0f} s", flush=True)
E.render(L, f"{o.saida}/{o.cena}", o.escala, o.amostras, o.luz.split(","), janela=[float(x) for x in o.janela.split(",")] if o.janela else None)
print(f"{o.cena}: pronto em {time.time() - t:.0f} s", flush=True)
