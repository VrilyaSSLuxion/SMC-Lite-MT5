# SMC Lite – MetaTrader 5

Supply- und Demand-Zonen für MetaTrader 5, ab V2 mit **BUY- und SELL-Signalen**, Positions-Boxen, Filtern und Backtest-Tabelle. Die Zonen stammen aus dem TradingView-Indikator „FluidTrades - SMC Lite“ von Pmgjiv, die Signale habe ich ergänzt.

[![SMC Lite v2](bilder/infokarte-smc-lite-v2.png)](https://github.com/VrilyaSSLuxion/SMC-Lite-MT5/releases/tag/v2)

> Keine Anlageberatung. Alle Ergebnisse sind Rückrechnungen und sagen nichts über die Zukunft aus. Die Chart-Ausschnitte sind ausgesuchte Beispiele.

## Welche Datei brauche ich?

| Indikator | Wofür | Download |
|---|---|---|
| **SMC Lite v2** | Zonen plus BUY/SELL, Boxen, Filter, Backtest-Tabelle und Alarme | [EX5](https://github.com/VrilyaSSLuxion/SMC-Lite-MT5/releases/download/v2/SMCLite_v2.ex5) · [Quellcode MQ5](https://github.com/VrilyaSSLuxion/SMC-Lite-MT5/releases/download/v2/SMCLite_v2.mq5) |
| **SMC Lite v1** | nur die Zonen, wie das Original | [EX5](https://github.com/VrilyaSSLuxion/SMC-Lite-MT5/releases/download/v1/SMCLite_v1.ex5) · [Quellcode MQ5](https://github.com/VrilyaSSLuxion/SMC-Lite-MT5/releases/download/v1/SMCLite_v1.mq5) |

Einrichten:

1. In MT5 auf **Datei → Dateiordner öffnen** klicken und die EX5-Datei nach `MQL5\Indicators` legen.
2. Im **Navigator** mit der rechten Maustaste auf „Indikatoren“ klicken und **Aktualisieren** wählen.
3. Den Indikator in den Chart ziehen. Alle Einstellungen stehen im Reiter „Eingaben“.

## Wann gibt es ein Signal?

Ganz oben in den Einstellungen steht die **Signalart**. BUY ist beschrieben, SELL gilt umgekehrt:

| Signalart | BUY |
|---|---|
| **Zonen-Abpraller** (voreingestellt) | Der Kurs war von einer Demand-Zone weg, läuft sie an, und eine steigende Kerze schließt wieder darüber |
| **Abpraller + Struktur** | dasselbe, aber nur wenn das letzte Hoch ein HH und das letzte Tief ein HL ist |
| **BOS** | Eine Kerze schließt über einer Supply-Zone |
| **BOS + Rücklauf** | Nach dem BOS kommt der Kurs an die BOS-Linie zurück und schließt wieder darüber |
| **Abpraller oder BOS** | beides zusammen |
| **Aus** | nur Zonen, wie in V1 |

- Signale kommen erst bei **Kerzenschluss** und verschwinden danach nicht mehr.
- Eine Zone erscheint erst 10 Kerzen nach ihrem Hoch oder Tief, wie im Original. Vorher kann es dort kein Signal geben.
- Zeigen an einer Kerze Long und Short zugleich, gibt es kein Signal.

## Positions-Boxen und Tabelle

![Boxen und Backtest-Tabelle](bilder/smclite-v2-tabelle.png)

- Einstieg zur Eröffnung der nächsten Kerze, Ziel voreingestellt 1:2.
- Stop-Loss wählbar: Swing der letzten Kerzen, hinter der Zone, ATR oder Signalkerze.
- Werden Stop und Ziel in derselben Kerze erreicht, zählt das als Verlust.
- Die Tabelle zeigt mehrere RR-Stufen ohne und mit Gebühr. Rechts oben lässt sie sich minimieren.

## Filter

Jeder Filter ist einzeln schaltbar und am Anfang aus.

| Filter | Was er tut |
|---|---|
| 1 Trend-EMA | voreingestellt EMA 200 vom 4h-Chart: Kurs-Seite, Richtung, beides oder schnelle über langsamer EMA |
| 2 Zweite EMA | dasselbe noch einmal, voreingestellt EMA 200 auf dem Chart selbst |
| 3 Volumen-Spitze | Signale nach einer Volumen-Spitze meiden oder verlangen |
| 4 Absorption | langer Docht bei viel Volumen: meiden oder verlangen |
| 5 ADX | nur unter oder nur über einer Grenze |
| 6 Stop-Abstand | lässt Signale weg, deren Stop-Loss zu nah liegt |

- **Punkte-Modus:** Statt „alle müssen passen“ geht auch „mindestens X müssen passen“ (Filter 1 bis 5).
- **Graues ✕:** zeigt auf Wunsch, welche Signale aussortiert wurden. Der Grund steht im Tooltip.
- Von höheren Zeitebenen zählen nur fertige Kerzen. MT5 baut 4h-Kerzen nach der Serverzeit des Brokers, die EMA kann deshalb etwas anders liegen als bei TradingView.

![Beide EMA-Filter an, aussortierte Signale als graues ✕](bilder/smclite-v2-filter.png)

## Ehrliches Ergebnis

Ein verlässlicher Vorteil ist **nicht nachgewiesen**. Mit Gebühren war in der Rückrechnung über alle Märkte zusammen **jede** getestete Einstellung im Minus.

BTC (Oktober 2019 bis Dezember 2026) und Gold (Januar 2021 bis Dezember 2026), je 15 Minuten, 30 Minuten und 1 Stunde. Stop am Swing der letzten 5 Kerzen, Ziel 1:2, Ergebnis in R je 100 Trades, in Klammern mit 0,05 % Gebühr je Seite:

| Signalart | Filter | Trades | bis Dezember 2024 | ab Januar 2025 |
|---|---|---|---|---|
| Zonen-Abpraller | ohne | 22.780 | −13,3 (−55,1) | −1,9 (−95,2) |
| Zonen-Abpraller | beide EMAs | 4.871 | −4,8 (−40,7) | +3,4 (−73,7) |
| Abpraller + Struktur | ohne | 6.120 | −14,8 (−54,3) | −3,0 (−114,6) |
| Abpraller + Struktur | beide EMAs | 2.086 | −4,3 (−40,8) | −3,9 (−70,9) |
| BOS | ohne | 21.582 | −8,0 (−25,2) | +3,6 (−19,2) |
| BOS | beide EMAs | 11.721 | −1,5 (−17,9) | +9,2 (−10,7) |
| BOS + Rücklauf | ohne | 5.344 | −10,9 (−34,9) | +3,8 (−28,1) |
| BOS + Rücklauf | beide EMAs | 3.025 | −4,8 (−26,7) | +5,3 (−22,2) |
| Abpraller oder BOS | ohne | 44.268 | −10,8 (−41,0) | +1,1 (−55,1) |
| Abpraller oder BOS | beide EMAs | 16.552 | −2,5 (−25,0) | +7,9 (−26,4) |

Was man daraus lesen kann:

- Der voreingestellte **Zonen-Abpraller** war ohne Filter in beiden Zeiträumen im Minus. Er zeigt gut, wo etwas passiert, ist allein aber kein Handelssystem.
- **BOS** hat besser abgeschnitten, und die EMA-Filter haben fast überall geholfen. Ein Plus ohne Gebühren gab es aber nur im neueren Zeitraum.
- Auf kleinen Zeiteinheiten liegt der Stop nah, deshalb fressen Gebühren und Spread den Rest auf.
- Der Stop „hinter der Zone“ hat das Bild nicht gedreht.
- Es wurden viele Kombinationen verglichen, und die drei Zeiteinheiten desselben Marktes überschneiden sich. Im echten Handel ist eher mit schwächeren Werten zu rechnen. Gold bis Dezember 2025 ist aus dem Token PAXG gerechnet.

## Für eigene EAs

Alle Signale lassen sich mit `iCustom` und `CopyBuffer` auslesen (ab Kerze 1).

```mql5
int h=iCustom(_Symbol,_Period,"SMCLite_v2",true);         // true = nur rechnen, nichts zeichnen
int h=iCustom(_Symbol,_Period,"SMCLite_v2",true,"",2);    // Signalart 2 = BOS
```

| Puffer | Inhalt |
|---|---|
| 0 / 1 | BUY / SELL (1 oder 0) |
| 2 / 3 | Stop-Loss / Ziel |
| 4 | Signal ohne Filter (1, −1 oder 0) |
| 5 / 6 | EMA von Filter 1 / Filter 2 |

## Versionen

Jede Version ist ein eigener Commit mit Tag und eigenem [Release](https://github.com/VrilyaSSLuxion/SMC-Lite-MT5/releases).

| Version | Datum | Änderung |
|---|---|---|
| **v1** (`v1`) | 30.12.2026 | Übertragung von „FluidTrades - SMC Lite“ nach MT5: Zonen, POI, BOS, HH/LH/HL/LL, ZigZag |
| **v2** (`v2`) | 30.12.2026 | BUY/SELL-Signale mit fünf Signalarten, Positions-Boxen, sechs Filter mit Punkte-Modus, Backtest-Tabelle, Alarme, Puffer für EAs |

Geprüft: Die Zonen von v2 und die Signale in 18 Einstellungen wurden auf 12.000 BTC-Kerzen mit einer unabhängigen Nachrechnung in Python verglichen, dazu 60 live zugespielte Kerzen mit Alarmen. Alles stimmte überein. Nicht geprüft: der direkte Vergleich mit dem Original in TradingView, der Strategietester von MT5 sowie Push- und E-Mail-Alarme.

## Herkunft und Lizenz

- Zonen, BOS, Struktur und ZigZag: „FluidTrades - SMC Lite“ (TradingView) von Pmgjiv. Die Signale, Boxen und Filter gehören nicht zum Original.
- Lizenz: [Mozilla Public License 2.0](LICENSE), wie das Original.
- Verwandt: [VuManChu Cipher B und Kombi mit SMC Lite](https://github.com/VrilyaSSLuxion/VuManChu-Cipher-B-MT5)

Meine Webseite: [Trading Tools](https://vrilyassluxion.github.io/tools/?bereich=metatrader) · [Indikatoren](https://vrilyassluxion.github.io/indikatoren/)
