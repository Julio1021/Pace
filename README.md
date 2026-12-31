# PACE

Aplicativo Android (Flutter) de corrida de rua: grava corridas por GPS (inclusive com a tela bloqueada), importa o histórico de outros apps (.tcx/.gpx) e mostra histórico, parciais e evolução com dados reais.

## Baixar no celular

Abra a Release **ultima** do repositório e baixe o `pace.apk`:
https://github.com/Julio1021/Pace/releases/tag/ultima

## Assinatura (uma vez só)

Para que as atualizações instalem por cima sem apagar as corridas, todas as versões precisam da mesma chave. Ela fica nos **Secrets** do repositório (nunca no código):

- `PACE_KEYSTORE_B64` — o arquivo da chave (.jks) em base64
- `PACE_KEYSTORE_PASSWORD` — a senha da chave

Configure em **Settings › Secrets and variables › Actions › New repository secret**. Sem eles, o APK sai com uma assinatura temporária (funciona, mas cada versão exige desinstalar a anterior). Guarde uma cópia da chave e da senha em local seguro: sem elas não dá para atualizar o app instalado.

## Como gerar uma nova versão

Qualquer envio (push) para a branch `main` dispara o GitHub Actions (`.github/workflows/build.yml`), que:

1. gera as pastas nativas com `flutter create` e aplica a configuração de `tool/setup_platforms.py` (permissões, assinatura, minSdk 26);
2. roda a análise do código e os testes;
3. gera prints das telas na branch `saida`;
4. compila o APK e publica na Release `ultima`.

Também dá para rodar manualmente em **Actions › Compilar app › Run workflow**.

## Estrutura

- `lib/core` — tema e formatação (pt-BR, métrico, 24 h)
- `lib/domain` — modelos e cálculos puros (distância, filtro de GPS, pausa automática, pace, parciais, elevação, estatísticas)
- `lib/data` — banco SQLite, importação TCX/GPX, exportação GPX/TCX e backup
- `lib/services/recorder.dart` — o treino em andamento (contas, parciais, voz); `recorder_live.dart` guarda a situação e continua o treino quando o app volta
- `lib/domain/black_box.dart` — leitura do arquivo em que o gravador do Android escreve
- `platform/android/kotlin` — parte nativa: `TrackService.kt` (gravador), `Engine.kt` (app vivo sem tela), `Bridge.kt` (conversa com o Flutter)
- `lib/ui` — telas e componentes
- `lib/ui/glass` — o vidro de cartões, folhas, botões e menus, em dois acabamentos que se trocam em Perfil, "Vidro das telas". No translúcido (`shaders/claro.frag`) dá para ver a paisagem de verdade: o miolo é um véu que escurece só o que a letra branca precisa, calculado ponto a ponto a partir de uma foto dela (`veiled`, em `backdrop.dart`), e a beirada é uma lente; as páginas sem cenário têm o lago atrás (`landscape.dart`). No fosco (`shaders/vidro.frag`) a cor vem dessa foto desfocada. Nos dois, a luz acompanha a inclinação do celular (`tilt.dart`)
- O verde do app também se troca em Perfil, "Verde-limão": os tons dos dois ficam em `Greens` (`lib/core/theme.dart`), cada tela pega o dela por `Pal`, e a cor nova se espalha a partir do dedo (`ui/widgets/look_change.dart`). O uniforme do Guará, as paisagens, as medalhas e o ícone não mudam
- `lib/ui/world/place_scene.dart` — os lugares à frente de quem vai sair (`Place`): nove de corrida e três de pedal, um por dia ou o que a pessoa escolheu em Correr, Ajustes, "Paisagem" (`ui/widgets/place_picker.dart`). Cada um é uma imagem por hora do dia, feita em 3D por `tool/cenarios` (`cenas.py` e `lugares.py`; a branch `cenarios` rende na nuvem), e um mapa do que se mexe nela: lago (`shaders/agua.frag`), queda d'água, mar e vento nas flores (`shaders/vivo.frag`, pintado só nos trechos de `alive.dart`, que `acabamento.py` gera). Os patos (`ducks.dart`, modelados em `tool/cenarios/patos.py`) são malhas que o app gira, ilumina com a luz da hora e reflete na água a cada quadro
- `test` — testes de cálculo e importação (com corridas reais do NRC em `test/fixtures`, com a longitude deslocada para não expor o local)

## Como a gravação resiste ao segundo plano

- **Gravador separado.** `TrackService` roda num processo próprio (`:gps`) e escreve cada posição na hora em `files/gps/<treino>.log` (linhas `F` posição, `B` batida a cada 10 s, `E` acontecimento). `estado.json` diz se há um treino valendo.
- **App com situação salva.** A cada 2 s os pontos e a situação completa do treino vão para o banco na mesma transação, com a posição já lida do arquivo. Ao voltar, `Recorder.wake()` parte daí e relê o resto: o resultado é igual ao de quem nunca caiu.
- **Um segura o outro.** O gravador se prende ao `EngineService`, que mantém o app vivo mesmo fechado nos recentes e faz o Android recriá-lo. Ao abrir o app, a tela sempre ganha um motor Flutter novo, que continua dos dados salvos. Se o gravador cair, voltam a ligá-lo o próprio Android (`START_STICKY`), o app e um alarme de segurança (70 s). Depois de reiniciar o celular, o `BootReceiver`.
- **GPS em força total.** Durante a gravação, `TrackService` pede ao chip o rastreio completo (`GnssMeasurementRequest.setFullTracking`, Android 12+) e mede o ritmo das posições. Com satélites em uso e menos de uma posição por segundo, insiste: pedido mais rápido, leitura direta do chip (`Nmea.kt`) e GPS religado.
- **Modo bolso.** Se o celular desligar o GPS quando a tela apaga e os pedidos não resolverem, a tela fica acesa no mínimo e o sensor de proximidade a apaga no bolso. O gravador lembra disso para o próximo treino.
- **Teste da tela apagada.** Fica no Perfil e diz de onde veio cada posição (satélite, ou Wi-Fi e torres) e a causa medida quando falta. Resultados de versões antigas são refeitos a partir do arquivo do teste.
- **Limites.** Buraco de até 3 min conta tempo e distância em linha reta; maior que isso, o trecho fica de fora. Parado por mais de 10 min, o app pergunta em vez de voltar a gravar.
- **Teste.** `[emulador]` na mensagem de um commit na branch `design` roda `tool/emulador/roda.py` num Android 12 e num 14 emulados, encerrando os processos de propósito; o resultado vai para a branch `saida-emulador`.

## Regras de cálculo

- GPS: descarta precisão pior que 20 m, saltos acima de 9 m/s e deslocamentos menores que 3 m (estes contam com a posição seguinte).
- Largada e saltos do GPS (`lib/domain/fix_gate.dart`): um trecho só começa quando três posições seguidas batem entre si. Um salto espera: se o GPS volta para o caminho, era erro; se fica quatro posições no lugar novo, o trecho recomeça dali, sem contar o salto, e os metros daqueles segundos vêm da velocidade medida pelo satélite. Mudança de lugar nos primeiros 20 s apaga do mapa o começo errado.
- Pausa automática: abaixo de 0,8 m/s por 8 s; retoma acima de 1,2 m/s.
- Pace atual: janela móvel de 30 s; pace médio = tempo em movimento ÷ distância; arredondado ao segundo.
- Parciais: tempo de passagem de cada km interpolado entre os pontos vizinhos.
- Calorias (estimativa): 1,0 kcal × peso (kg) × km.
- Elevação: média móvel de 5 pontos e histerese de 2 m.
- Importação: totais vêm do resumo (`Lap`) do TCX; se o GPS cobre menos de 90% da distância, a corrida é marcada como "GPS parcial" e não mostra parciais.
- Duplicadas: mesmo início (até 2 min) e distância (até 3%).
