//+------------------------------------------------------------------+
//|                                                   SMCLite_v2.mq5 |
//|  SMC Lite für MetaTrader 5 mit BUY- und SELL-Signalen            |
//|  Zonen, BOS, HH/LL und ZigZag: Übertragung von                   |
//|  "FluidTrades - SMC Lite" (TradingView, Pine v5, © Pmgjiv)       |
//|                                                                  |
//|  This source code is subject to the terms of the Mozilla Public  |
//|  License 2.0 at https://mozilla.org/MPL/2.0/                     |
//+------------------------------------------------------------------+
// NEU IN v2 (die Zonen rechnen genau wie in v1; die Signale gehören nicht zum Original von Pmgjiv)
//
// SIGNALE, immer erst bei Kerzenschluss, danach verschwinden sie nicht mehr. BUY (SELL umgekehrt):
//   Zonen-Abpraller      Kurs war von einer Demand-Zone weg, läuft sie an, und eine Kerze schließt wieder darüber.
//                        Höchstens X Kerzen nach dem Anlaufen, ein Signal je Anlauf.
//   Abpraller + Struktur dasselbe, aber nur wenn letztes Hoch und Tief HH und HL sind
//   BOS                  Kerze schließt über einer Supply-Zone
//   BOS + Rücklauf       nach dem BOS kommt der Kurs an die BOS-Linie zurück und schließt wieder darüber
//   Abpraller oder BOS
//   Zeigen an einer Kerze Long und Short zugleich, gibt es kein Signal.
//
// POSITIONS-BOXEN UND TABELLE: Einstieg zur Eröffnung der nächsten Kerze. SL und TP in derselben Kerze zählen als Verlust.
//
// FILTER, einzeln schaltbar und am Anfang aus: zwei Trend-EMAs, Volumen-Spitze, Absorption, ADX, Stop-Abstand.
//   Höhere Zeitebenen werden aus den Chart-Kerzen gebaut, es zählen nur fertige Kerzen. Fehlt Verlauf, passt der Filter nicht.
//   MT5 baut 4h-Kerzen nach der Serverzeit des Brokers, die EMA kann deshalb etwas anders liegen als bei TradingView.
//
// BUFFER FÜR EAs (iCustom + CopyBuffer, ab Kerze 1 lesen):
//   0 BUY (1/0)   1 SELL (1/0)   2 Stop-Loss   3 Ziel   4 Signal ohne Filter (1 / -1 / 0)   5 EMA Filter 1   6 EMA Filter 2
//   int h=iCustom(_Symbol,_Period,"SMCLite_v2",true);        // true = nur rechnen, nichts zeichnen
//   int h=iCustom(_Symbol,_Period,"SMCLite_v2",true,"",1);   // Signalart 1 = Abpraller + Struktur
//   MT5 zählt jede Überschrift (input group) als Text-Parameter mit: dort "" übergeben.
//+------------------------------------------------------------------+
#property copyright "Zonen: Original © Pmgjiv (MPL 2.0) - MQL5-Fassung mit Signalen: VrilyaSSLuxion"
#property link      "https://mozilla.org/MPL/2.0/"
#property version   "2.00"
#property description "SMC Lite V2: Supply-/Demand-Zonen mit BUY- und SELL-Signalen, Positions-Boxen, Filtern und Backtest-Tabelle"
#property description "Nach \"FluidTrades - SMC Lite\" von Pmgjiv. Kein sicheres Handelssignal, keine Anlageberatung."
#property indicator_chart_window
#property indicator_buffers 7
#property indicator_plots   7
#property indicator_type1   DRAW_NONE
#property indicator_label1  "BUY"
#property indicator_type2   DRAW_NONE
#property indicator_label2  "SELL"
#property indicator_type3   DRAW_NONE
#property indicator_label3  "Stop-Loss"
#property indicator_type4   DRAW_NONE
#property indicator_label4  "Ziel"
#property indicator_type5   DRAW_NONE
#property indicator_label5  "Signal ohne Filter"
#property indicator_type6   DRAW_LINE
#property indicator_label6  "EMA Filter 1"
#property indicator_width6  2
#property indicator_type7   DRAW_LINE
#property indicator_label7  "EMA Filter 2"
#property indicator_width7  2

//+------------------------------------------------------------------+
//| Einstellungen                                                    |
//+------------------------------------------------------------------+
enum ENUM_SIGNAL
  {
   SIG_ABPRALL   = 0,   // Zonen-Abpraller
   SIG_STRUKTUR  = 1,   // Zonen-Abpraller + Struktur (HH + HL oder LH + LL)
   SIG_BOS       = 2,   // BOS: Zone wird durchbrochen
   SIG_RUECKLAUF = 3,   // BOS + Rücklauf an die Linie
   SIG_KOMBI     = 4,   // Abpraller oder BOS
   SIG_AUS       = 5    // Aus (nur Zonen wie in V1)
  };
enum ENUM_STOP
  {
   SL_SWING = 0,        // Swing-Hoch/Tief der letzten Kerzen
   SL_ZONE  = 1,        // Hinter der Zone
   SL_ATR   = 2,        // ATR
   SL_KERZE = 3         // Hoch/Tief der Signalkerze
  };
enum ENUM_F_EMA
  {
   FE_AUS = 0,          // Aus
   FE_KURS,             // Kurs über EMA: nur Long, darunter: nur Short
   FE_RICHTUNG,         // EMA steigt: nur Long, fällt: nur Short
   FE_BEIDES,           // Kurs UND Richtung müssen passen
   FE_STAPEL            // Schnelle EMA über langsamer: nur Long, sonst Short
  };
enum ENUM_F_WAHL
  {
   FW_AUS = 0,          // Aus
   FW_MEIDEN,           // Meiden (kein Signal danach)
   FW_NUR               // Verlangen (Signal nur danach)
  };
enum ENUM_F_ADX
  {
   FA_AUS = 0,          // Aus
   FA_UNTER,            // Nur unter der Grenze (kein starker Trend)
   FA_UEBER             // Nur über der Grenze (starker Trend)
  };
enum ENUM_POS
  {
   POS_OL = 0,          // oben links
   POS_OR,              // oben rechts
   POS_UL,              // unten links
   POS_UR               // unten rechts
  };
enum ENUM_CALC_MODE
  {
   CALC_LIVE   = 0,   // Wie TradingView (laufende Kerze zählt mit)
   CALC_CLOSED = 1    // Nur geschlossene Kerzen (nichts verschwindet wieder)
  };

input bool           InpOnlyCalc      = false;       // Nur rechnen, nichts zeichnen (für EAs)

input group "=== Signale ==="
input ENUM_SIGNAL    InpSignal        = SIG_ABPRALL; // Signalart
input int            InpWarte         = 5;           // Abpraller: höchstens X Kerzen nach dem Anlaufen (0 = sofort)
input bool           InpKerze         = true;        // Signalkerze muss in Signalrichtung schließen
input bool           InpFrisch        = false;       // Abpraller: nur beim ersten Anlaufen einer Zone
input int            InpRetestMax     = 20;          // Rücklauf: höchstens X Kerzen nach dem BOS

input group "=== Stop-Loss (gilt für Boxen und Tabelle) ==="
input ENUM_STOP      InpSlArt         = SL_SWING;    // Stop-Loss Art
input int            InpSlSwing       = 5;           // Swing: Anzahl Kerzen (mit Signalkerze)
input double         InpSlPuffer      = 0.0;         // Swing, Zone, Signalkerze: Puffer (x ATR 50)
input double         InpSlAtr         = 1.5;         // ATR: Abstand (x ATR 50)

input group "=== Filter 1: Trend-EMA (Standard: EMA 200 vom 4h-Chart) ==="
input ENUM_F_EMA      InpF1Art        = FE_AUS;      // Filter 1
input ENUM_TIMEFRAMES InpF1TF         = PERIOD_H4;   // Zeitebene der EMA
input int             InpF1Len        = 200;         // EMA Länge
input int             InpF1Schnell    = 50;          // Länge der schnellen EMA (nur für "Schnelle EMA ...")
input int             InpF1Zur        = 5;           // Richtung: Vergleich mit dem Wert vor X Kerzen
input color           InpF1Farbe      = C'41,98,255'; // Farbe der Linie

input group "=== Filter 2: Zweite EMA (Standard: EMA 200 auf dem Chart) ==="
input ENUM_F_EMA      InpF2Art        = FE_AUS;      // Filter 2
input ENUM_TIMEFRAMES InpF2TF         = PERIOD_CURRENT; // Zeitebene der EMA (aktuell = Chart)
input int             InpF2Len        = 200;         // EMA Länge
input int             InpF2Schnell    = 50;          // Länge der schnellen EMA (nur für "Schnelle EMA ...")
input int             InpF2Zur        = 5;           // Richtung: Vergleich mit dem Wert vor X Kerzen
input color           InpF2Farbe      = C'255,152,0'; // Farbe der Linie

input group "=== Filter 3: Volumen-Spitzen ==="
input ENUM_F_WAHL     InpF3Art        = FW_AUS;      // Filter 3
input double          InpF3Fak        = 2.0;         // Spitze = mindestens X-faches Durchschnitts-Volumen
input int             InpF3Kerzen     = 5;           // In den letzten X Kerzen (mit Signalkerze)

input group "=== Filter 4: Absorption (langer Docht bei viel Volumen) ==="
input ENUM_F_WAHL     InpF4Art        = FW_AUS;      // Filter 4
input double          InpF4Fak        = 1.5;         // Mindestens X-faches Durchschnitts-Volumen
input double          InpF4Docht      = 40.0;        // Docht: mindestens X % der Kerze
input int             InpF4Kerzen     = 5;           // In den letzten X Kerzen (mit Signalkerze)

input group "=== Filter 5: ADX (Trendstärke) ==="
input ENUM_F_ADX      InpF5Art        = FA_AUS;      // Filter 5
input ENUM_TIMEFRAMES InpF5TF         = PERIOD_CURRENT; // Zeitebene (aktuell = Chart)
input int             InpF5Len        = 14;          // ADX Länge
input double          InpF5Grenze     = 25.0;        // Grenze

input group "=== Filter 6: Stop-Loss zu nah (Gebühren fressen den Gewinn) ==="
input double          InpF6Pct        = 0.0;         // Signal weglassen, wenn der Stop näher ist als X % (0 = aus)

input group "=== Filter: Punkte und Anzeige ==="
input int             InpFPunkte      = 0;           // So viele der Filter 1-5 müssen passen (0 = alle aktiven)
input int             InpFVolLen      = 50;          // Durchschnitts-Volumen über X Kerzen davor
input bool            InpFLinien      = true;        // EMA-Linien der aktiven Filter zeigen
input bool            InpFWeg         = false;       // Aussortierte Signale als graues ✕ zeigen

input group "=== BUY/SELL Labels ==="
input bool           InpLabelShow     = true;        // Labels anzeigen
input int            InpLabelSize     = 8;           // Schriftgröße
input color          InpBuyColor      = C'61,255,0'; // BUY Farbe
input color          InpSellColor     = C'255,0,0';  // SELL Farbe

input group "=== Positions-Boxen ==="
input bool           InpBoxShow       = true;        // Positions-Boxen anzeigen
input double         InpBoxRR         = 2.0;         // Gewinnziel in R (2 = doppelter Stop-Abstand)
input bool           InpBoxMulti      = true;        // Jedes Signal handeln (aus = immer nur ein Trade)
input bool           InpBoxLoss       = true;        // Verlust-Trades auch zeigen
input int            InpBoxMax        = 100;         // Anzahl gezeichneter Trades (die letzten)
input int            InpBoxBars       = 120;         // Lange Boxen ausblenden ab (Kerzen, 0 = nie)
input color          InpBoxTP         = C'8,153,129'; // Farbe Gewinn-Bereich
input color          InpBoxSL         = C'242,54,69'; // Farbe Verlust-Bereich
input int            InpBoxTransp     = 80;          // Transparenz %

input group "=== Backtest-Tabelle ==="
input bool           InpTabShow       = true;        // Tabelle anzeigen
input bool           InpTabKlein      = false;       // Beim ersten Laden minimiert
input ENUM_POS       InpTabPos        = POS_OR;      // Position
input string         InpTabRR         = "1, 1.5, 2, 3, 5"; // RR-Stufen (mit Komma getrennt)
input double         InpFeePct        = 0.05;        // Gebühr pro Seite in %
input int            InpTabSize       = 8;           // Schriftgröße

input group "=== Alarme (bei Kerzenschluss) ==="
input bool           InpAlPopup       = false;       // Alarm-Fenster in MT5
input bool           InpAlPush        = false;       // Push aufs Handy (MetaQuotes-ID nötig)
input bool           InpAlMail        = false;       // E-Mail
input bool           InpAlSound       = false;       // Nur Ton abspielen
input string         InpAlFile        = "alert.wav"; // Ton-Datei

input group "=== Zonen: Berechnung ==="
input int            InpSwingLength   = 10;          // Swing High/Low Länge (1-50)
input int            InpHistory       = 20;          // Anzahl Zonen je Seite (5-50)
input double         InpBoxWidth      = 2.5;         // Supply/Demand Zonenhöhe (1-10)
input ENUM_CALC_MODE InpCalcMode      = CALC_LIVE;   // Zonen und BOS zeichnen (Signale immer bei Kerzenschluss)
input int            InpMaxBars       = 20000;       // Max. Kerzen berechnen (0 = alle)

input group "=== Zonen: Anzeige ==="
input bool           InpShowZigZag    = false;       // ZigZag anzeigen
input bool           InpShowSwings    = false;       // HH/LH/HL/LL anzeigen
input int            InpFontSize      = 8;           // Schriftgröße

input group "=== Farben (Transparenz: 0 = deckend, 100 = unsichtbar) ==="
input color          InpSupplyColor   = C'237,237,237'; // Supply Farbe
input int            InpSupplyTransp  = 70;          // Supply Transparenz %
input color          InpSupplyOutline = clrWhite;    // Supply Rahmen Farbe
input int            InpSupplyOutTr   = 75;          // Supply Rahmen Transparenz %
input color          InpDemandColor   = clrAqua;     // Demand Farbe
input int            InpDemandTransp  = 70;          // Demand Transparenz %
input color          InpDemandOutline = clrWhite;    // Demand Rahmen Farbe
input int            InpDemandOutTr   = 75;          // Demand Rahmen Transparenz %
input color          InpBosColor      = clrWhite;    // BOS Text Farbe
input color          InpPoiColor      = clrWhite;    // POI / Zonen Text Farbe
input int            InpPoiTransp     = 90;          // POI Linie Transparenz %
input color          InpSwingColor    = clrBlack;    // HH/LH/HL/LL Farbe
input color          InpZigZagColor   = clrBlack;    // ZigZag Farbe
input bool           InpAutoContrast  = true;        // Unsichtbare Farben an Hintergrund anpassen

input group "=== Sonstiges ==="
input string         InpPrefix        = "SMCLite2";  // Objekt-Präfix (bei 2x im selben Chart ändern)

//+------------------------------------------------------------------+
//| Konstanten                                                       |
//+------------------------------------------------------------------+
#define ATR_LEN        50     // ta.atr(50)
#define MAX_ZONES      50     // Obergrenze für InpHistory
#define MAX_DRAWINGS   500    // wie max_boxes/lines/labels_count im Original
#define EXTEND_BARS    1000   // ersetzt extend.right

// Objektarten; Objekt-ID = Zeit * 100 + Art
#define K_FILL         0      // + 10 Supply / + 20 Demand
#define K_OUTLINE      1
#define K_POILINE      2
#define K_ZONETEXT     3
#define K_POITEXT      4
#define K_BOS_SUPPLY   30     // Linie, +1 = Text
#define K_BOS_DEMAND   32
#define K_SWING_HIGH   40
#define K_SWING_LOW    41
#define K_ZIGZAG       50     // 50-52

//+------------------------------------------------------------------+
//| Datenstrukturen                                                  |
//+------------------------------------------------------------------+
struct SZone
  {
   bool              active;
   double            top;
   double            bottom;
   double            poi;
   int               iLeft;
   datetime          tLeft;
   // nur für die Signale
   bool              weg;      // Kurs war zuletzt außerhalb der Zone
   bool              fertig;   // für diesen Anlauf gab es schon ein Signal
   int               anlauf;   // Kerze, an der die Zone zuletzt angelaufen wurde (-1 = noch nie)
   int               zahl;     // Anzahl Anläufe
   double            extrem;   // tiefster / höchster Kurs seit dem Anlaufen
  };

struct SBos
  {
   int               type;     // 1 = Supply gebrochen, -1 = Demand gebrochen
   double            price;
   datetime          tLeft;
   datetime          tMid;
   datetime          tRight;
  };

struct SSwing
  {
   int               type;     // 1 = Hoch, -1 = Tief
   bool              higher;   // >= vorheriger Wert
   double            price;
   datetime          t;
  };

struct SZig
  {
   datetime          tHigh;
   double            pHigh;
   datetime          tLow;
   double            pLow;
  };

struct SState
  {
   // ATR (Wilder / RMA)
   double            atr;
   double            trSum;
   int               trCount;
   // letzte Swings
   double            lastSwingHigh;
   double            lastSwingLow;
   int               stHigh;   // letztes Hoch: 1 = HH, -1 = LH, 0 = noch keins
   int               stLow;    // letztes Tief: 1 = HL, -1 = LL, 0 = noch keins
   // BOS an der aktuellen Kerze
   bool              brUp,brDn;
   double            brUpPoi,brUpRef,brDnPoi,brDnRef;
   // Zonen, Index 0 = neueste
   SZone             supply[MAX_ZONES];
   SZone             demand[MAX_ZONES];
   // ZigZag
   bool              dirUp;
   double            zzHigh;
   double            zzLow;
   datetime          zzHighTime;
   datetime          zzLowTime;
   // Zeichnungen
   SBos              bos[];
   SSwing            swings[];
   SZig              zigs[];
  };

//+------------------------------------------------------------------+
//| Globale Variablen                                                |
//+------------------------------------------------------------------+
SState   g_state;            // Stand nach der letzten geschlossenen Kerze
SState   g_view;             // angezeigter Stand (ggf. mit laufender Kerze)
int      g_swing   = 10;
int      g_history = 20;
double   g_width   = 2.5;
string   g_prefix  = "";
int      g_begin   = 0;      // erste berechnete Kerze (= bar_index 0)
int      g_next    = 0;      // nächste zu verarbeitende geschlossene Kerze
datetime g_lastClosed = 0;
datetime g_rightTime  = 0;
ulong    g_hash    = 0;
bool     g_ready   = false;
color    g_bg      = clrNONE;
long     g_ids[];            // vorhandene Objekte (sortiert)
ulong    g_sigs[];           // deren Koordinaten als Prüfsumme (gleiche Reihenfolge)
long     g_newIds[];         // Objekte des laufenden Durchgangs
ulong    g_newSigs[];
int      g_newCount = 0;
int      g_warte    = 5;
datetime g_zeit[];           // Kerzenzeiten
double   g_bufBuy[],g_bufSell[],g_bufStop[],g_bufZiel[],g_bufRoh[],g_ema1[],g_ema2[];

//+------------------------------------------------------------------+
//| Init / Deinit                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_swing   = (int)MathMax(1, MathMin(50, InpSwingLength));
   g_history = (int)MathMax(5, MathMin(MAX_ZONES, InpHistory));
   g_width   = MathMax(1.0, MathMin(10.0, InpBoxWidth));
   if(g_swing != InpSwingLength || g_history != InpHistory || g_width != InpBoxWidth)
      PrintFormat("SMC Lite: Eingabe außerhalb des Bereichs, benutzt wird Swing=%d, Zonen=%d, Höhe=%.1f",
                  g_swing, g_history, g_width);

   g_warte = MathMax(0, InpWarte);
   SetIndexBuffer(0, g_bufBuy, INDICATOR_DATA);
   SetIndexBuffer(1, g_bufSell, INDICATOR_DATA);
   SetIndexBuffer(2, g_bufStop, INDICATOR_DATA);
   SetIndexBuffer(3, g_bufZiel, INDICATOR_DATA);
   SetIndexBuffer(4, g_bufRoh, INDICATOR_DATA);
   SetIndexBuffer(5, g_ema1, INDICATOR_DATA);
   SetIndexBuffer(6, g_ema2, INDICATOR_DATA);
   for(int i = 0; i < 7; i++)
      PlotIndexSetDouble(i, PLOT_EMPTY_VALUE, EMPTY_VALUE);
   PlotIndexSetInteger(5, PLOT_LINE_COLOR, InpF1Farbe);
   PlotIndexSetInteger(6, PLOT_LINE_COLOR, InpF2Farbe);
   if(InpF1Art == FE_AUS || InpOnlyCalc || !InpFLinien)
      PlotIndexSetInteger(5, PLOT_DRAW_TYPE, DRAW_NONE);
   if(InpF2Art == FE_AUS || InpOnlyCalc || !InpFLinien)
      PlotIndexSetInteger(6, PLOT_DRAW_TYPE, DRAW_NONE);
   g_dpi = MathMax(1.0, TerminalInfoInteger(TERMINAL_SCREEN_DPI) / 96.0);
   g_resNr = (int)(GetMicrosecondCount() % 1000000);
   ArrayResize(g_img, 0);
   ArrayInitialize(g_sicht, 0.0);
   g_alarmZeit = 0;
   g_klein = (GlobalVariableCheck(KnopfName()) ? GlobalVariableGet(KnopfName()) > 0.5 : InpTabKlein);

   g_prefix = InpPrefix + "_" + _Symbol + "_" + IntegerToString(PeriodSeconds()) + "_";
   g_ready  = false;
   g_next   = 0;
   g_hash   = 0;
   ArrayResize(g_ids, 0);
   ArrayResize(g_sigs, 0);
   if(!InpOnlyCalc)
      ObjectsDeleteAll(0, g_prefix);

   IndicatorSetString(INDICATOR_SHORTNAME, "SMC Lite V2 (" + IntegerToString(g_swing) + ")");
   if(!InpOnlyCalc)
      EventSetTimer(1);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   if(!InpOnlyCalc)
     {
      EventKillTimer();
      ObjectsDeleteAll(0, g_prefix);
      ChartRedraw();
     }
   for(int i = 0; i < ArraySize(g_img); i++)
      ResourceFree(g_img[i].res);
   ResourceFree(ResName("B"));
   ResourceFree(ResName("T"));
   ResourceFree(ResName("K"));
  }

//+------------------------------------------------------------------+
//| Für geänderte Hintergrundfarben schickt MT5 kein Ereignis        |
//+------------------------------------------------------------------+
void OnTimer()
  {
   if(!g_ready || InpOnlyCalc)
      return;
   if((color)ChartGetInteger(0, CHART_COLOR_BACKGROUND) != g_bg)
      Render(true);
   else
      Boxen(false);
  }

//+------------------------------------------------------------------+
//| Berechnung                                                       |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
  {
   if(rates_total < 2 * g_swing + 2)
      return(0);

   ArraySetAsSeries(time,  false);
   ArraySetAsSeries(high,  false);
   ArraySetAsSeries(low,   false);
   ArraySetAsSeries(close, false);
   ArraySetAsSeries(open,  false);
   ArraySetAsSeries(tick_volume, false);
   ArraySetAsSeries(volume, false);

   const int live = rates_total - 1;      // Index der laufenden Kerze

   // Neuberechnung beim Start und wenn sich die Historie verschoben hat
   bool full = (prev_calculated <= 0 || !g_ready || g_next < 1 || g_next > live ||
                time[g_next - 1] != g_lastClosed);
   ArrayResize(g_zeit, rates_total, 5000);
   ArrayResize(g_vol, rates_total, 5000);
   ArrayResize(g_rel, rates_total, 5000);
   ArrayResize(g_abs, rates_total, 5000);
   if(full)
     {
      ResetState(g_state);
      g_begin = (InpMaxBars > 0 ? (int)MathMax(0, rates_total - MathMax(InpMaxBars, 2 * g_swing + ATR_LEN)) : 0);
      g_next  = 0;                         // Filter laufen ab der ältesten Kerze, Zonen ab g_begin
      FilterStart();
      SignalStart();
      long echt = 0;
      for(int i = 0; i < live; i++)
         echt += (volume[i] > 0 ? 1 : 0);
      g_echtVol = (echt * 2 > live);       // echtes Volumen, falls vorhanden, sonst Tick-Volumen
      // Alarme nur für Signale ab jetzt, nicht für die Vergangenheit
      if(g_alarmZeit == 0)
         g_alarmZeit = time[live - 1];
     }
   for(int i = (full ? 0 : g_next); i < rates_total; i++)
     {
      g_zeit[i]    = time[i];
      g_bufBuy[i]  = 0.0;
      g_bufSell[i] = 0.0;
      g_bufRoh[i]  = 0.0;
      g_bufStop[i] = EMPTY_VALUE;
      g_bufZiel[i] = EMPTY_VALUE;
      g_ema1[i]    = EMPTY_VALUE;
      g_ema2[i]    = EMPTY_VALUE;
     }

   bool changed = full;
   for(; g_next < live; g_next++)
     {
      const int k = g_next;
      g_vol[k] = (double)(g_echtVol ? volume[k] : tick_volume[k]);
      const int erlaubt = FilterKerze(k, time[k], open[k], high[k], low[k], close[k]);
      changed = true;
      if(k < g_begin)
         continue;
      ProcessBar(g_state, k, time, high, low, close);
      TradesKerze(k, high[k], low[k]);
      SignalKerze(k, erlaubt, time, open, high, low, close, !full && k == live - 1);
     }
   g_lastClosed = time[g_next - 1];

   if(InpOnlyCalc)
     {
      g_ready = true;
      return(rates_total);
     }

   if(InpCalcMode == CALC_LIVE)
     {
      g_view = g_state;
      ProcessBar(g_view, live, time, high, low, close);
     }
   else if(changed)
      g_view = g_state;

   const ulong hash = StateHash(g_view);
   if(changed || hash != g_hash)
     {
      g_hash      = hash;
      g_rightTime = time[live] + (datetime)((long)EXTEND_BARS * PeriodSeconds());
      g_ready     = true;
      Render(false);
     }
   return(rates_total);
  }

//+------------------------------------------------------------------+
//| Startzustand                                                     |
//+------------------------------------------------------------------+
void ResetState(SState &s)
  {
   s.atr           = 0.0;
   s.trSum         = 0.0;
   s.trCount       = 0;
   s.lastSwingHigh = 0.0;
   s.lastSwingLow  = 0.0;
   s.stHigh        = 0;
   s.stLow         = 0;
   s.brUp          = false;
   s.brDn          = false;
   s.dirUp         = false;
   s.zzHigh        = 0.0;
   s.zzLow         = DBL_MAX;
   s.zzHighTime    = 0;
   s.zzLowTime     = 0;
   for(int i = 0; i < MAX_ZONES; i++)
     {
      ClearZone(s.supply[i]);
      ClearZone(s.demand[i]);
     }
   ArrayResize(s.bos, 0, MAX_DRAWINGS + 1);
   ArrayResize(s.swings, 0, MAX_DRAWINGS + 1);
   ArrayResize(s.zigs, 0, MAX_DRAWINGS + 1);
  }

void ClearZone(SZone &z)
  {
   z.active = false;
   z.top    = 0.0;
   z.bottom = 0.0;
   z.poi    = 0.0;
   z.iLeft  = 0;
   z.tLeft  = 0;
   z.weg    = false;
   z.fertig = false;
   z.anlauf = -1;
   z.zahl   = 0;
   z.extrem = 0.0;
  }

//+------------------------------------------------------------------+
//| Eine Kerze verarbeiten (entspricht einem Pine-Skriptdurchlauf)   |
//+------------------------------------------------------------------+
void ProcessBar(SState &s, const int i, const datetime &time[], const double &high[],
                const double &low[], const double &close[])
  {
   UpdateAtr(s, i, high, low, close);
   s.brUp = false;
   s.brDn = false;

   const int c = i - g_swing;                         // Mitte des Pivot-Fensters
   if(c - g_swing >= g_begin)
     {
      bool pivotHigh, pivotLow, isMax, isMin;
      CheckExtremes(c, high, low, pivotHigh, pivotLow, isMax, isMin);

      // Neues Swing High, sonst neues Swing Low (else-if wie im Original)
      if(pivotHigh)
        {
         AddSwing(s, 1, high[c], time[c], high[c] >= s.lastSwingHigh);
         s.stHigh = (high[c] >= s.lastSwingHigh ? 1 : -1);
         s.lastSwingHigh = high[c];
         AddZone(s.supply, 1, high[c], s.atr, c, time[c]);
        }
      else if(pivotLow)
        {
         AddSwing(s, -1, low[c], time[c], low[c] >= s.lastSwingLow);
         s.stLow = (low[c] >= s.lastSwingLow ? 1 : -1);
         s.lastSwingLow = low[c];
         AddZone(s.demand, -1, low[c], s.atr, c, time[c]);
        }

      UpdateZigZag(s, high[c], low[c], time[c], isMax, isMin);
     }

   BreakZones(s, s.supply,  1, i, time, close);
   BreakZones(s, s.demand, -1, i, time, close);
  }

//+------------------------------------------------------------------+
//| ta.atr(50): Start mit SMA, danach RMA                            |
//+------------------------------------------------------------------+
void UpdateAtr(SState &s, const int i, const double &high[], const double &low[], const double &close[])
  {
   double tr = high[i] - low[i];
   if(i > g_begin)
      tr = MathMax(tr, MathMax(MathAbs(high[i] - close[i - 1]), MathAbs(low[i] - close[i - 1])));

   if(s.trCount < ATR_LEN)
     {
      s.trCount++;
      s.trSum += tr;
      if(s.trCount == ATR_LEN)
         s.atr = s.trSum / ATR_LEN;
     }
   else
      s.atr = (s.atr * (ATR_LEN - 1) + tr) / ATR_LEN;
  }

//+------------------------------------------------------------------+
//| Pivots und Extremwerte im Fenster c-n .. c+n                     |
//| pivothigh/pivotlow: bei Gleichstand gilt die neuere Kerze.       |
//| isMax/isMin (ZigZag): Gleichstand ist erlaubt.                   |
//+------------------------------------------------------------------+
void CheckExtremes(const int c, const double &high[], const double &low[],
                   bool &pivotHigh, bool &pivotLow, bool &isMax, bool &isMin)
  {
   pivotHigh = pivotLow = isMax = isMin = true;
   for(int k = 1; k <= g_swing && (isMax || isMin); k++)
     {
      if(high[c - k] > high[c] || high[c + k] > high[c])
         isMax = false;
      if(high[c + k] == high[c])
         pivotHigh = false;
      if(low[c - k] < low[c] || low[c + k] < low[c])
         isMin = false;
      if(low[c + k] == low[c])
         pivotLow = false;
     }
   pivotHigh = pivotHigh && isMax;
   pivotLow  = pivotLow  && isMin;
  }

//+------------------------------------------------------------------+
//| HH/LH/HL/LL merken                                               |
//+------------------------------------------------------------------+
void AddSwing(SState &s, const int type, const double price, const datetime t, const bool higher)
  {
   int n = ArraySize(s.swings);
   ArrayResize(s.swings, n + 1, MAX_DRAWINGS + 1);
   s.swings[n].type   = type;
   s.swings[n].higher = higher;
   s.swings[n].price  = price;
   s.swings[n].t      = t;
   if(n + 1 > MAX_DRAWINGS)
      ArrayRemove(s.swings, 0, 1);
  }

//+------------------------------------------------------------------+
//| Neue Zone, sofern im Umkreis von 2 ATR keine gleichartige liegt  |
//+------------------------------------------------------------------+
void AddZone(SZone &zones[], const int type, const double value, const double atr,
             const int iLeft, const datetime tLeft)
  {
   const double buffer = atr * (g_width / 10.0);
   const double top    = (type == 1 ? value : value + buffer);
   const double bottom = (type == 1 ? value - buffer : value);
   const double poi    = (top + bottom) / 2.0;
   const bool   hasAtr = (atr > 0.0);

   if(hasAtr)
      for(int i = 0; i < g_history; i++)
         if(zones[i].active && poi >= zones[i].poi - atr * 2.0 && poi <= zones[i].poi + atr * 2.0)
            return;

   // Älteste Zone fällt heraus. Gebrochene Zonen belegen ihren Platz weiter (wie im Original).
   for(int i = g_history - 1; i > 0; i--)
      zones[i] = zones[i - 1];

   zones[0].active = hasAtr;                // ohne ATR (erste 50 Kerzen) bleibt die Zone unsichtbar
   zones[0].top    = top;
   zones[0].bottom = bottom;
   zones[0].poi    = poi;
   zones[0].iLeft  = iLeft;
   zones[0].tLeft  = tLeft;
   zones[0].weg    = false;
   zones[0].fertig = false;
   zones[0].anlauf = -1;
   zones[0].zahl   = 0;
   zones[0].extrem = 0.0;
  }

//+------------------------------------------------------------------+
//| Gebrochene Zonen in BOS-Linien umwandeln                         |
//+------------------------------------------------------------------+
void BreakZones(SState &s, SZone &zones[], const int type, const int i,
                const datetime &time[], const double &close[])
  {
   for(int k = 0; k < g_history; k++)
     {
      if(!zones[k].active)
         continue;
      if(type == 1 ? close[i] < zones[k].top : close[i] > zones[k].bottom)
         continue;

      int n = ArraySize(s.bos);
      ArrayResize(s.bos, n + 1, MAX_DRAWINGS + 1);
      s.bos[n].type   = type;
      s.bos[n].price  = zones[k].poi;
      s.bos[n].tLeft  = zones[k].tLeft;
      s.bos[n].tMid   = time[(zones[k].iLeft + i) / 2];
      s.bos[n].tRight = time[i];
      if(n + 1 > MAX_DRAWINGS)
         ArrayRemove(s.bos, 0, 1);
      zones[k].active = false;
      if(type == 1 && !s.brUp)
        {
         s.brUp    = true;
         s.brUpPoi = zones[k].poi;
         s.brUpRef = zones[k].bottom;
        }
      if(type == -1 && !s.brDn)
        {
         s.brDn    = true;
         s.brDnPoi = zones[k].poi;
         s.brDnRef = zones[k].top;
        }
     }
  }

//+------------------------------------------------------------------+
//| ZigZag                                                           |
//+------------------------------------------------------------------+
void UpdateZigZag(SState &s, const double hi, const double lo, const datetime t,
                  const bool isMax, const bool isMin)
  {
   if(s.dirUp)
     {
      if(isMin && lo < s.zzLow)
        {
         s.zzLow     = lo;
         s.zzLowTime = t;
         AddZig(s, true);
        }
      if(isMax && hi > s.zzLow)
        {
         s.zzHigh     = hi;
         s.zzHighTime = t;
         s.dirUp      = false;
         AddZig(s, false);
        }
     }

   if(!s.dirUp)
     {
      if(isMax && hi > s.zzHigh)
        {
         s.zzHigh     = hi;
         s.zzHighTime = t;
         AddZig(s, true);
        }
      if(isMin && lo < s.zzHigh)
        {
         s.zzLow     = lo;
         s.zzLowTime = t;
         s.dirUp     = true;
         AddZig(s, false);
         if(isMax && hi > s.zzLow)
           {
            s.zzHigh     = hi;
            s.zzHighTime = t;
            s.dirUp      = false;
            AddZig(s, false);
           }
        }
     }
  }

void AddZig(SState &s, const bool replaceLast)
  {
   int n = ArraySize(s.zigs);
   if(replaceLast && n > 0)
      n--;
   ArrayResize(s.zigs, n + 1, MAX_DRAWINGS + 1);
   s.zigs[n].tHigh = s.zzHighTime;
   s.zigs[n].pHigh = s.zzHigh;
   s.zigs[n].tLow  = s.zzLowTime;
   s.zigs[n].pLow  = s.zzLow;
   if(n + 1 > MAX_DRAWINGS)
      ArrayRemove(s.zigs, 0, 1);
  }

//+------------------------------------------------------------------+
//| FILTER (nur geschlossene Kerzen, kein Blick in die Zukunft)      |
//+------------------------------------------------------------------+
// Höhere Zeitebenen werden aus den Chart-Kerzen gebaut: Es zählt nur eine fertige höhere Kerze,
// und es muss nichts nachgeladen werden. Gestartet wird bei der ältesten Kerze im Chart.
class CHtf
  {
private:
   bool              m_chart;
   int               m_sec,m_tfSec;
   ENUM_TIMEFRAMES   m_tf;
   bool              m_offen;
   long              m_topf;
   long              Topf(const datetime t) const
     {
      if(m_tf==PERIOD_MN1)
        {
         MqlDateTime d;
         TimeToStruct(t,d);
         return((long)d.year*12+d.mon);
        }
      if(m_tf==PERIOD_W1)
         return(((long)t+4*86400)/604800);
      return((long)t/m_tfSec);
     }
public:
   double            h,l,c;           // Werte der zuletzt fertigen Kerze
   double            lh,ll,lc;        // Kerze im Aufbau
   void              Init(const ENUM_TIMEFRAMES tf)
     {
      m_sec=PeriodSeconds();
      m_tf=(tf==PERIOD_CURRENT ? _Period : tf);
      m_tfSec=PeriodSeconds(m_tf);
      m_chart=(m_tfSec<=m_sec);
      m_offen=false;
     }
   bool              Chart(void) const { return(m_chart); }
   ENUM_TIMEFRAMES   Tf(void) const { return(m_chart ? _Period : m_tf); }
   //--- true = eine höhere Kerze, die VOR der Kerze t endete, wurde erst jetzt erkannt (Kurslücke)
   bool              Luecke(const datetime t)
     {
      if(m_chart || !m_offen || Topf(t)==m_topf)
         return(false);
      h=lh; l=ll; c=lc;
      m_offen=false;
      return(true);
     }
   //--- true = mit dieser Chart-Kerze ist auch die höhere Kerze fertig
   bool              Fertig(const datetime t,const double hi,const double lo,const double cl)
     {
      if(m_chart)
        {
         h=hi; l=lo; c=cl;
         return(true);
        }
      if(!m_offen)
        {
         m_offen=true;
         m_topf=Topf(t);
         lh=hi;
         ll=lo;
        }
      lh=MathMax(lh,hi);
      ll=MathMin(ll,lo);
      lc=cl;
      if(Topf(t+m_sec)==m_topf)
         return(false);
      h=lh; l=ll; c=lc;
      m_offen=false;
      return(true);
     }
  };

class CEma
  {
private:
   int               m_len,m_n;
   double            m_sum;
public:
   double            v;
   void              Init(const int len) { m_len=MathMax(1,len); m_n=0; m_sum=0.0; v=0.0; }
   bool              Da(void) const { return(m_n>=m_len); }
   void              Neu(const double x)
     {
      if(m_n<m_len)
        {
         m_n++;
         m_sum+=x;
         if(m_n==m_len)
            v=m_sum/m_len;
        }
      else
         v+=(x-v)*2.0/(m_len+1.0);
     }
  };

class CFilterEma
  {
private:
   CHtf              m_h;
   CEma              m_lang,m_kurz;
   double            m_alt[];         // letzte Werte für die Richtung
   int               m_zur,m_n;
   ENUM_F_EMA        m_art;
   void              Neu(void)
     {
      m_lang.Neu(m_h.c);
      m_kurz.Neu(m_h.c);
      if(!m_lang.Da())
         return;
      for(int j=m_zur; j>0; j--)
         m_alt[j]=m_alt[j-1];
      m_alt[0]=m_lang.v;
      m_n++;
     }
public:
   void              Init(const ENUM_F_EMA art,const ENUM_TIMEFRAMES tf,const int len,const int kurz,const int zur)
     {
      m_art=art;
      m_h.Init(tf);
      m_lang.Init(len);
      m_kurz.Init(kurz);
      m_zur=MathMax(1,zur);
      m_n=0;
      ArrayResize(m_alt,m_zur+1);
      ArrayInitialize(m_alt,0.0);
     }
   bool              Da(void) const { return(m_lang.Da()); }
   double            Wert(void) const { return(m_lang.v); }
   ENUM_TIMEFRAMES   Tf(void) const { return(m_h.Tf()); }
   //--- Bit 0 = passt zu Long, Bit 1 = passt zu Short
   int               Kerze(const datetime t,const double hi,const double lo,const double cl)
     {
      if(m_h.Luecke(t))
         Neu();
      if(m_h.Fertig(t,hi,lo,cl))
         Neu();
      if(!m_lang.Da())
         return(0);
      const int kurs=(cl>m_lang.v ? 1 : cl<m_lang.v ? 2 : 0);
      const int ri=(m_n<=m_zur ? 0 : m_alt[0]>m_alt[m_zur] ? 1 : m_alt[0]<m_alt[m_zur] ? 2 : 0);
      switch(m_art)
        {
         case FE_KURS:     return(kurs);
         case FE_RICHTUNG: return(ri);
         case FE_BEIDES:   return(kurs&ri);
         case FE_STAPEL:   return(!m_kurz.Da() ? 0 : m_kurz.v>m_lang.v ? 1 : m_kurz.v<m_lang.v ? 2 : 0);
         default:          break;
        }
      return(3);
     }
  };

class CFilterAdx                       // Wilder, wie "ADX" in TradingView
  {
private:
   CHtf              m_h;
   int               m_len,m_n,m_nx;
   double            m_ph,m_pl,m_pc,m_tr,m_p,m_m,m_sx;
   void              Neu(void)
     {
      if(m_n>0)
        {
         const double up=m_h.h-m_ph,dn=m_pl-m_h.l;
         const double p=(up>dn && up>0.0 ? up : 0.0),m=(dn>up && dn>0.0 ? dn : 0.0);
         const double tr=MathMax(m_h.h-m_h.l,MathMax(MathAbs(m_h.h-m_pc),MathAbs(m_h.l-m_pc)));
         if(m_n<=m_len)
           {
            m_tr+=tr/m_len;
            m_p+=p/m_len;
            m_m+=m/m_len;
           }
         else
           {
            m_tr+=(tr-m_tr)/m_len;
            m_p+=(p-m_p)/m_len;
            m_m+=(m-m_m)/m_len;
           }
         if(m_n>=m_len)
           {
            const double s=m_p+m_m,dx=(s>0.0 ? 100.0*MathAbs(m_p-m_m)/s : 0.0);
            if(m_nx<m_len)
              {
               m_nx++;
               m_sx+=dx;
               if(m_nx==m_len)
                  v=m_sx/m_len;
              }
            else
               v+=(dx-v)/m_len;
           }
        }
      m_n++;
      m_ph=m_h.h;
      m_pl=m_h.l;
      m_pc=m_h.c;
     }
public:
   double            v;
   void              Init(const ENUM_TIMEFRAMES tf,const int len)
     {
      m_h.Init(tf);
      m_len=MathMax(1,len);
      m_n=m_nx=0;
      m_ph=m_pl=m_pc=m_tr=m_p=m_m=m_sx=v=0.0;
     }
   bool              Da(void) const { return(m_nx>=m_len); }
   ENUM_TIMEFRAMES   Tf(void) const { return(m_h.Tf()); }
   void              Kerze(const datetime t,const double hi,const double lo,const double cl)
     {
      if(m_h.Luecke(t))
         Neu();
      if(m_h.Fertig(t,hi,lo,cl))
         Neu();
     }
  };

CFilterEma g_f1,g_f2;
CFilterAdx g_f5;
bool   g_fEin[5];
int    g_fAktiv=0,g_fSoll=0;
int    g_fBits[5];                    // Ergebnis je Filter an der aktuellen Kerze
double g_volSumme=0.0;
double g_vol[];                       // Volumen je Kerze
double g_rel[];                       // Volumen im Verhältnis zum Durchschnitt davor (-1 = unbekannt)
uchar  g_abs[];                       // Absorptions-Muster je Kerze
bool   g_echtVol=false;

void FilterStart(void)
  {
   g_fEin[0]=(InpF1Art!=FE_AUS);
   g_fEin[1]=(InpF2Art!=FE_AUS);
   g_fEin[2]=(InpF3Art!=FW_AUS);
   g_fEin[3]=(InpF4Art!=FW_AUS);
   g_fEin[4]=(InpF5Art!=FA_AUS);
   g_fAktiv=0;
   for(int j=0; j<5; j++)
     {
      g_fAktiv+=(g_fEin[j] ? 1 : 0);
      g_fBits[j]=3;
     }
   g_fSoll=(InpFPunkte<=0 ? g_fAktiv : MathMin(InpFPunkte,g_fAktiv));
   g_f1.Init(InpF1Art,InpF1TF,InpF1Len,InpF1Schnell,InpF1Zur);
   g_f2.Init(InpF2Art,InpF2TF,InpF2Len,InpF2Schnell,InpF2Zur);
   g_f5.Init(InpF5TF,InpF5Len);
   g_volSumme=0.0;
  }

//--- Bit 0 = Long erlaubt, Bit 1 = Short erlaubt
int FilterKerze(const int k,const datetime t,const double op,const double hi,const double lo,const double cl)
  {
   g_ema1[k]=EMPTY_VALUE;
   g_ema2[k]=EMPTY_VALUE;
   if(g_fAktiv==0)
      return(3);
   if(g_fEin[0])
     {
      g_fBits[0]=g_f1.Kerze(t,hi,lo,cl);
      if(g_f1.Da() && InpFLinien)
         g_ema1[k]=g_f1.Wert();
     }
   if(g_fEin[1])
     {
      g_fBits[1]=g_f2.Kerze(t,hi,lo,cl);
      if(g_f2.Da() && InpFLinien)
         g_ema2[k]=g_f2.Wert();
     }
   if(g_fEin[2] || g_fEin[3])
     {
      const int n=MathMax(1,InpFVolLen);
      g_rel[k]=(k>=n && g_volSumme>0.0 ? g_vol[k]/(g_volSumme/n) : -1.0);
      g_volSumme+=g_vol[k];
      if(k>=n)
         g_volSumme-=g_vol[k-n];
      g_abs[k]=0;
      const double r=hi-lo;
      if(g_rel[k]>=InpF4Fak && r>0.0)
        {
         const double mitte=(hi+lo)/2.0;
         if((MathMin(op,cl)-lo)/r*100.0>=InpF4Docht && cl>mitte)
            g_abs[k]|=1;
         if((hi-MathMax(op,cl))/r*100.0>=InpF4Docht && cl<mitte)
            g_abs[k]|=2;
        }
      if(g_fEin[2])
         g_fBits[2]=VolumenBits(k);
      if(g_fEin[3])
         g_fBits[3]=AbsorptionBits(k);
     }
   if(g_fEin[4])
     {
      g_f5.Kerze(t,hi,lo,cl);
      g_fBits[4]=(!g_f5.Da() ? 0 : (InpF5Art==FA_UNTER ? g_f5.v<InpF5Grenze : g_f5.v>InpF5Grenze) ? 3 : 0);
     }
   int l=0,s=0;
   for(int j=0; j<5; j++)
      if(g_fEin[j])
        {
         l+=(g_fBits[j]&1);
         s+=((g_fBits[j]>>1)&1);
        }
   return((l>=g_fSoll ? 1 : 0)|(s>=g_fSoll ? 2 : 0));
  }

bool VolumenBekannt(const int k,const int n) { return(k-n+1>=0 && g_rel[k-n+1]>=0.0); }

int VolumenBits(const int k)
  {
   const int n=MathMax(1,InpF3Kerzen);
   if(!VolumenBekannt(k,n))
      return(0);
   bool spitze=false;
   for(int j=k; j>k-n; j--)
      if(g_rel[j]>=InpF3Fak)
         spitze=true;
   return(spitze==(InpF3Art==FW_NUR) ? 3 : 0);
  }

int AbsorptionBits(const int k)
  {
   const int n=MathMax(1,InpF4Kerzen);
   if(!VolumenBekannt(k,n))
      return(0);
   int da=0;
   for(int j=k; j>k-n; j--)
      da|=g_abs[j];
   return(InpF4Art==FW_NUR ? da : (~da)&3);
  }

string TfText(const ENUM_TIMEFRAMES tf) { return(StringSubstr(EnumToString(tf),7)); }

string FilterName(const int j)
  {
   switch(j)
     {
      case 0:  return("EMA "+IntegerToString(InpF1Len)+" "+TfText(g_f1.Tf()));
      case 1:  return("EMA "+IntegerToString(InpF2Len)+" "+TfText(g_f2.Tf()));
      case 2:  return(InpF3Art==FW_NUR ? "Volumen-Spitze" : "keine Volumen-Spitze");
      case 3:  return(InpF4Art==FW_NUR ? "Absorption" : "keine Absorption");
      default: break;
     }
   return("ADX "+TfText(g_f5.Tf())+(InpF5Art==FA_UNTER ? " < " : " > ")+DoubleToString(InpF5Grenze,0));
  }

string FilterGrund(const int dir)
  {
   string t="";
   for(int j=0; j<5; j++)
      if(g_fEin[j])
         t+="\n"+FilterName(j)+": "+((g_fBits[j]&(dir==1 ? 1 : 2))!=0 ? "passt" : "passt nicht");
   return(t);
  }

//+------------------------------------------------------------------+
//| SIGNALE                                                          |
//+------------------------------------------------------------------+
struct SSignal
  {
   int               k;               // Signalkerze
   int               dir;             // 1 = BUY, -1 = SELL
   bool              ok;              // false = von den Filtern aussortiert
   datetime          t;
   double            y;
   string            tip;
  };
struct SRetest
  {
   bool              an;
   int               k;
   double            linie,ref;
  };
struct STrade
  {
   int               dir,left,right;
   datetime          tSig;
   double            entry,sl,risk,tp;
   int               res;             // 0 = offen, 1 = Gewinn, -1 = Verlust
   uint              offen;           // Bit je RR-Stufe
  };
SSignal g_sig[];
STrade  g_tr[];
int     g_trOffen[];                  // Nummern der Trades, die noch laufen
SRetest g_reUp,g_reDn;
double  g_rr[];                       // RR-Stufen, die letzte ist das Ziel der Boxen
int     g_rN[],g_rWin[];
double  g_rSum[],g_rFee[];
int     g_lsN[2],g_lsWin[2];
double  g_lsSum[2],g_lsFee[2];
datetime g_alarmZeit=0;

void SignalStart(void)
  {
   ArrayResize(g_sig,0,2000);
   ArrayResize(g_tr,0,2000);
   ArrayResize(g_trOffen,0,500);
   g_reUp.an=false;
   g_reDn.an=false;
   string w[];
   const int n=MathMin(12,StringSplit(InpTabRR,',',w));
   ArrayResize(g_rr,0);
   for(int j=0; j<n; j++)
     {
      const double x=StringToDouble(w[j]);
      if(x>0.0)
        {
         const int m=ArraySize(g_rr);
         ArrayResize(g_rr,m+1);
         g_rr[m]=x;
        }
     }
   const int m=ArraySize(g_rr);
   ArrayResize(g_rr,m+1);
   g_rr[m]=MathMax(0.1,InpBoxRR);
   ArrayResize(g_rN,m+1);
   ArrayResize(g_rWin,m+1);
   ArrayResize(g_rSum,m+1);
   ArrayResize(g_rFee,m+1);
   ArrayInitialize(g_rN,0);
   ArrayInitialize(g_rWin,0);
   ArrayInitialize(g_rSum,0.0);
   ArrayInitialize(g_rFee,0.0);
   ArrayInitialize(g_lsN,0);
   ArrayInitialize(g_lsWin,0);
   ArrayInitialize(g_lsSum,0.0);
   ArrayInitialize(g_lsFee,0.0);
  }

//--- Abpraller: Zone wird von außen angelaufen, hält, und die Kerze schließt wieder außerhalb
bool ZonenAbpraller(SZone &z[],const int dir,const int k,const double op,const double hi,const double lo,const double cl,double &ref)
  {
   bool da=false;
   for(int j=0; j<g_history; j++)
     {
      if(!z[j].active)
         continue;
      const double rand=(dir==1 ? z[j].top : z[j].bottom);          // dem Kurs zugewandte Kante
      const bool   drin=(dir==1 ? lo<=rand : hi>=rand);
      if(k==z[j].iLeft+g_swing)                                     // Zone ist gerade erst entstanden
        {
         z[j].weg=!drin;
         continue;
        }
      if(drin && z[j].weg)
        {
         z[j].anlauf=k;
         z[j].zahl++;
         z[j].fertig=false;
         z[j].extrem=(dir==1 ? lo : hi);
        }
      if(z[j].anlauf>=0 && !z[j].fertig && k-z[j].anlauf<=g_warte)
        {
         z[j].extrem=(dir==1 ? MathMin(z[j].extrem,lo) : MathMax(z[j].extrem,hi));
         const bool raus=(dir==1 ? cl>rand : cl<rand);
         const bool farbe=(!InpKerze || (dir==1 ? cl>op : cl<op));
         if(raus && farbe && (!InpFrisch || z[j].zahl==1))
           {
            z[j].fertig=true;
            const double r=(dir==1 ? MathMin(z[j].bottom,z[j].extrem) : MathMax(z[j].top,z[j].extrem));
            ref=(!da ? r : dir==1 ? MathMin(ref,r) : MathMax(ref,r));
            da=true;
           }
        }
      z[j].weg=!drin;
     }
   return(da);
  }

//--- Rücklauf an die BOS-Linie
bool Ruecklauf(SRetest &r,const int dir,const int k,const double op,const double hi,const double lo,const double cl,double &ref)
  {
   if(!r.an || k<=r.k)
      return(false);
   if(k-r.k>MathMax(1,InpRetestMax) || (dir==1 ? cl<r.linie : cl>r.linie))
     {
      r.an=false;
      return(false);
     }
   if((dir==1 ? lo>r.linie : hi<r.linie) || (dir==1 ? cl<=r.linie : cl>=r.linie) || (InpKerze && (dir==1 ? cl<=op : cl>=op)))
      return(false);
   r.an=false;
   ref=(dir==1 ? MathMin(r.ref,lo) : MathMax(r.ref,hi));
   return(true);
  }

double StopPreis(const int dir,const int k,const double ref,const double &high[],const double &low[],const double &close[])
  {
   const double puffer=InpSlPuffer*g_state.atr;
   switch(InpSlArt)
     {
      case SL_ZONE:
         return(ref-dir*puffer);
      case SL_ATR:
         return(close[k]-dir*InpSlAtr*g_state.atr);
      case SL_KERZE:
         return((dir==1 ? low[k] : high[k])-dir*puffer);
      default:
         break;
     }
   double x=(dir==1 ? low[k] : high[k]);
   for(int j=k-1; j>k-MathMax(1,InpSlSwing) && j>=0; j--)
      x=(dir==1 ? MathMin(x,low[j]) : MathMax(x,high[j]));
   return(x-dir*puffer);
  }

void SignalKerze(const int k,const int erlaubt,const datetime &time[],const double &open[],const double &high[],
                 const double &low[],const double &close[],const bool neu)
  {
   const double o=open[k],h=high[k],l=low[k],c=close[k];
   double refL=0.0,refS=0.0,x=0.0;
   const bool abL=ZonenAbpraller(g_state.demand,1,k,o,h,l,c,refL);
   const bool abS=ZonenAbpraller(g_state.supply,-1,k,o,h,l,c,refS);
   const bool bosL=(g_state.brUp),bosS=(g_state.brDn);
   double reL=0.0,reS=0.0;
   const bool rkL=Ruecklauf(g_reUp,1,k,o,h,l,c,reL);
   const bool rkS=Ruecklauf(g_reDn,-1,k,o,h,l,c,reS);
   if(bosL)
     {
      g_reUp.an=true;
      g_reUp.k=k;
      g_reUp.linie=g_state.brUpPoi;
      g_reUp.ref=g_state.brUpRef;
     }
   if(bosS)
     {
      g_reDn.an=true;
      g_reDn.k=k;
      g_reDn.linie=g_state.brDnPoi;
      g_reDn.ref=g_state.brDnRef;
     }

   bool   sl=false,ss=false;
   string gl="",gs="";
   const bool strL=(g_state.stHigh==1 && g_state.stLow==1),strS=(g_state.stHigh==-1 && g_state.stLow==-1);
   switch(InpSignal)
     {
      case SIG_ABPRALL:
         sl=abL;
         ss=abS;
         break;
      case SIG_STRUKTUR:
         sl=(abL && strL);
         ss=(abS && strS);
         break;
      case SIG_BOS:
         sl=bosL;
         ss=bosS;
         break;
      case SIG_RUECKLAUF:
         sl=rkL;
         ss=rkS;
         refL=reL;
         refS=reS;
         break;
      case SIG_KOMBI:
         sl=(abL || bosL);
         ss=(abS || bosS);
         break;
      default:
         break;
     }
   if(InpSignal==SIG_BOS || (InpSignal==SIG_KOMBI && !abL))
      refL=MathMin(g_state.brUpRef,l);
   if(InpSignal==SIG_BOS || (InpSignal==SIG_KOMBI && !abS))
      refS=MathMax(g_state.brDnRef,h);

   if(sl==ss)                          // nichts oder widersprüchlich
      return;
   const int    dir=(sl ? 1 : -1);
   const double stop=StopPreis(dir,k,dir==1 ? refL : refS,high,low,close);
   const double abst=(c-stop)*dir;
   if(abst<=0.0)
      return;
   g_bufRoh[k]=dir;
   const bool nah=(InpF6Pct>0.0 && abst/MathAbs(c)*100.0<InpF6Pct);
   const bool ok=((erlaubt&(dir==1 ? 1 : 2))!=0 && !nah);

   const string art=(InpSignal==SIG_RUECKLAUF ? "Rücklauf an die BOS-Linie" :
                     (InpSignal==SIG_BOS || (InpSignal==SIG_KOMBI && !(dir==1 ? abL : abS))) ? (dir==1 ? "BOS nach oben" : "BOS nach unten") :
                     (dir==1 ? "Abpraller an Demand" : "Abpraller an Supply")+(InpSignal==SIG_STRUKTUR ? (dir==1 ? " (HH + HL)" : " (LH + LL)") : ""));
   const int n=ArraySize(g_sig);
   ArrayResize(g_sig,n+1,2000);
   g_sig[n].k=k;
   g_sig[n].dir=dir;
   g_sig[n].ok=ok;
   g_sig[n].t=time[k];
   g_sig[n].y=(dir==1 ? l : h);
   g_sig[n].tip=(dir==1 ? "BUY" : "SELL")+(ok ? "" : " aussortiert")+": "+art+FilterGrund(dir)+(nah ? "\nStop zu nah" : "");
   if(!ok)
      return;

   g_bufBuy[k]=(dir==1 ? 1.0 : 0.0);
   g_bufSell[k]=(dir==-1 ? 1.0 : 0.0);
   g_bufStop[k]=stop;
   TradeAuf(k+1,dir,open[k+1],stop,time[k]);
   if(neu)
      Alarm(dir,time[k],c,stop,art);
  }

//+------------------------------------------------------------------+
//| TRADES: Einstieg zur Eröffnung der Kerze nach dem Signal         |
//+------------------------------------------------------------------+
void TradeAuf(const int k,const int dir,const double entry,const double stop,const datetime tSig)
  {
   const double risk=(entry-stop)*dir;
   if(risk<=0.0 || (!InpBoxMulti && ArraySize(g_trOffen)>0))
      return;
   const int n=ArraySize(g_tr);
   ArrayResize(g_tr,n+1,2000);
   g_tr[n].dir=dir;
   g_tr[n].left=k;
   g_tr[n].right=k;
   g_tr[n].tSig=tSig;
   g_tr[n].entry=entry;
   g_tr[n].sl=stop;
   g_tr[n].risk=risk;
   g_tr[n].tp=entry+dir*g_rr[ArraySize(g_rr)-1]*risk;
   g_tr[n].res=0;
   g_tr[n].offen=(1u<<ArraySize(g_rr))-1;
   g_bufZiel[k-1]=g_tr[n].tp;
   const int m=ArraySize(g_trOffen);
   ArrayResize(g_trOffen,m+1,500);
   g_trOffen[m]=n;
  }

//--- SL und TP in derselben Kerze zählen als Verlust
void TradesKerze(const int k,const double hi,const double lo)
  {
   const int box=ArraySize(g_rr)-1;
   int m=0;
   const int anz=ArraySize(g_trOffen);
   for(int a=0; a<anz; a++)
     {
      const int i=g_trOffen[a];
      const int d=g_tr[i].dir;
      const bool aus=(d==1 ? lo<=g_tr[i].sl : hi>=g_tr[i].sl);
      for(int z=0; z<=box; z++)
        {
         if((g_tr[i].offen&(1u<<z))==0)
            continue;
         const double tp=g_tr[i].entry+d*g_rr[z]*g_tr[i].risk;
         const bool   ziel=(!aus && (d==1 ? hi>=tp : lo<=tp));
         if(!aus && !ziel)
            continue;
         const double fee=InpFeePct/100.0*(g_tr[i].entry+(ziel ? tp : g_tr[i].sl))/g_tr[i].risk;
         g_rN[z]++;
         g_rWin[z]+=(ziel ? 1 : 0);
         g_rSum[z]+=(ziel ? g_rr[z] : -1.0);
         g_rFee[z]+=fee;
         g_tr[i].offen&=~(1u<<z);
         if(z==box)
           {
            const int s=(d==1 ? 0 : 1);
            g_lsN[s]++;
            g_lsWin[s]+=(ziel ? 1 : 0);
            g_lsSum[s]+=(ziel ? g_rr[z] : -1.0);
            g_lsFee[s]+=fee;
            g_tr[i].res=(ziel ? 1 : -1);
            g_tr[i].right=k;
           }
        }
      if(g_tr[i].offen!=0 && (InpBoxMulti || g_tr[i].res==0))
         g_trOffen[m++]=i;
     }
   ArrayResize(g_trOffen,m,500);
  }

//+------------------------------------------------------------------+
//| ALARM bei Kerzenschluss, einmal je Signal                        |
//+------------------------------------------------------------------+
void Alarm(const int dir,const datetime t,const double preis,const double stop,const string art)
  {
   if(t<=g_alarmZeit || !(InpAlPopup || InpAlPush || InpAlMail || InpAlSound))
      return;
   g_alarmZeit=t;
   const string s="SMC Lite V2 "+(dir==1 ? "BUY " : "SELL ")+_Symbol+" "+TfText(_Period)+" @ "+DoubleToString(preis,_Digits)+
                  ", Stop "+DoubleToString(stop,_Digits)+" ("+art+")";
   if(InpAlPopup)
      Alert(s);
   if(InpAlPush)
      SendNotification(StringSubstr(s,0,250));
   if(InpAlMail)
      SendMail("SMC Lite V2 "+_Symbol,s);
   if(InpAlSound)
      PlaySound(InpAlFile);
  }

//+------------------------------------------------------------------+
//| Prüfsumme des sichtbaren Zustands: nur bei Änderung neu zeichnen |
//+------------------------------------------------------------------+
ulong HashAdd(const ulong h, const long v)
  {
   return((h ^ (ulong)v) * 1099511628211);
  }

ulong StateHash(const SState &s)
  {
   ulong h = 14695981039346656037;
   for(int i = 0; i < g_history; i++)
     {
      h = HashAdd(h, s.supply[i].active ? (long)s.supply[i].tLeft : 0);
      h = HashAdd(h, s.demand[i].active ? (long)s.demand[i].tLeft : 0);
     }
   int n = ArraySize(s.bos);
   h = HashAdd(h, n);
   if(n > 0)
      h = HashAdd(h, (long)s.bos[n - 1].tLeft);
   n = ArraySize(s.swings);
   h = HashAdd(h, n);
   if(n > 0)
      h = HashAdd(h, (long)s.swings[n - 1].t);
   n = ArraySize(s.zigs);
   h = HashAdd(h, n);
   if(n > 0)
     {
      h = HashAdd(h, (long)s.zigs[n - 1].tHigh);
      h = HashAdd(h, (long)s.zigs[n - 1].tLow);
     }
   return(h);
  }

//+------------------------------------------------------------------+
//| Farben: MT5-Objekte kennen keine Transparenz, daher wird die     |
//| Farbe mit dem Hintergrund gemischt.                              |
//+------------------------------------------------------------------+
int ColorR(const color c) { return((int)c & 0xFF); }
int ColorG(const color c) { return(((int)c >> 8) & 0xFF); }
int ColorB(const color c) { return(((int)c >> 16) & 0xFF); }

int MixPart(const int fg, const int bg, const int transp)
  {
   const int t = (int)MathMax(0, MathMin(100, transp));
   return((int)MathRound((fg * (100 - t) + bg * t) / 100.0));
  }

color Mix(const color fg, const int transp, const color bg)
  {
   return((color)(MixPart(ColorR(fg), ColorR(bg), transp) |
                  (MixPart(ColorG(fg), ColorG(bg), transp) << 8) |
                  (MixPart(ColorB(fg), ColorB(bg), transp) << 16)));
  }

double Luminance(const color c)
  {
   return(0.299 * ColorR(c) + 0.587 * ColorG(c) + 0.114 * ColorB(c));
  }

color Readable(const color c)
  {
   if(!InpAutoContrast || MathAbs(Luminance(c) - Luminance(g_bg)) >= 50.0)
      return(c);
   return(Luminance(g_bg) < 128.0 ? clrWhite : clrBlack);
  }

//+------------------------------------------------------------------+
//| Objektverwaltung                                                 |
//+------------------------------------------------------------------+
long   ObjId(const datetime t, const int kind) { return((long)t * 100 + kind); }
string ObjName(const long id)                  { return(g_prefix + IntegerToString(id)); }

enum ENUM_OBJ_STATE { OBJ_NEW, OBJ_MOVED, OBJ_SAME };

// Merkt das Objekt für diesen Durchgang vor und meldet, was zu tun ist.
// Unveränderte Objekte werden nicht angefasst (bei ~1000 Objekten spürbar schneller).
ENUM_OBJ_STATE Want(const long id, const datetime t1, const double p1, const datetime t2, const double p2)
  {
   ulong sig = 14695981039346656037;
   sig = HashAdd(sig, (long)t1);
   sig = HashAdd(sig, (long)MathRound(p1 / _Point * 10.0));
   sig = HashAdd(sig, (long)t2);
   sig = HashAdd(sig, (long)MathRound(p2 / _Point * 10.0));

   if(g_newCount >= ArraySize(g_newIds))
     {
      ArrayResize(g_newIds, g_newCount + 512);
      ArrayResize(g_newSigs, g_newCount + 512);
     }
   g_newIds[g_newCount]  = id;
   g_newSigs[g_newCount] = sig;
   g_newCount++;

   const int p = FindId(g_ids, id);
   if(p < 0)
      return(OBJ_NEW);
   return(g_sigs[p] == sig ? OBJ_SAME : OBJ_MOVED);
  }

int FindId(const long &sorted[], const long id)
  {
   if(ArraySize(sorted) == 0)
      return(-1);
   const int p = ArrayBsearch(sorted, id);
   return(p >= 0 && sorted[p] == id ? p : -1);
  }

// Übernimmt den Durchgang als neuen Bestand und löscht überholte Objekte
void CommitObjects()
  {
   long sorted[];
   ArrayResize(g_newIds, g_newCount);
   ArrayResize(g_newSigs, g_newCount);
   ArrayCopy(sorted, g_newIds);
   if(g_newCount > 0)
      ArraySort(sorted);
   for(int i = 0; i < ArraySize(g_ids); i++)
      if(FindId(sorted, g_ids[i]) < 0)
         ObjectDelete(0, ObjName(g_ids[i]));

   ArrayResize(g_ids, g_newCount);
   ArrayResize(g_sigs, g_newCount);
   for(int i = 0; i < g_newCount; i++)
      g_ids[i] = sorted[i];
   for(int i = 0; i < g_newCount; i++)
     {
      // gleiche ID kann im ZigZag mehrfach vorkommen: alle Einträge gleich setzen
      int p = FindId(g_ids, g_newIds[i]);
      while(p > 0 && g_ids[p - 1] == g_newIds[i])
         p--;
      for(; p >= 0 && p < g_newCount && g_ids[p] == g_newIds[i]; p++)
         g_sigs[p] = g_newSigs[i];
     }
  }

void CommonProps(const string name, const bool back)
  {
   ObjectSetInteger(0, name, OBJPROP_BACK, back);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetString(0, name, OBJPROP_TOOLTIP, "\n");
  }

void DrawRect(const long id, const datetime t1, const double p1, const datetime t2, const double p2,
              const color clr, const bool fill, const bool force)
  {
   const string name = ObjName(id);
   const ENUM_OBJ_STATE st = Want(id, t1, p1, t2, p2);
   if(st == OBJ_NEW)
     {
      ObjectCreate(0, name, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
      ObjectSetInteger(0, name, OBJPROP_FILL, fill);
      CommonProps(name, true);
     }
   else if(st == OBJ_MOVED)
     {
      ObjectMove(0, name, 0, t1, p1);
      ObjectMove(0, name, 1, t2, p2);
     }
   if(st == OBJ_NEW || force)
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
  }

void DrawLine(const long id, const datetime t1, const double p1, const datetime t2, const double p2,
              const color clr, const int width, const bool back, const bool force)
  {
   const string name = ObjName(id);
   const ENUM_OBJ_STATE st = Want(id, t1, p1, t2, p2);
   if(st == OBJ_NEW)
     {
      ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
      ObjectSetInteger(0, name, OBJPROP_RAY_LEFT, false);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      CommonProps(name, back);
     }
   else if(st == OBJ_MOVED)
     {
      ObjectMove(0, name, 0, t1, p1);
      ObjectMove(0, name, 1, t2, p2);
     }
   if(st == OBJ_NEW || force)
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
  }

void DrawText(const long id, const datetime t, const double p, const string text,
              const ENUM_ANCHOR_POINT anchor, const int size, const color clr, const bool force)
  {
   const string name = ObjName(id);
   const ENUM_OBJ_STATE st = Want(id, t, p, 0, 0.0);
   if(st == OBJ_NEW)
     {
      ObjectCreate(0, name, OBJ_TEXT, 0, t, p);
      ObjectSetString(0, name, OBJPROP_TEXT, text);
      ObjectSetString(0, name, OBJPROP_FONT, "Arial");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
      CommonProps(name, false);
     }
   else if(st == OBJ_MOVED)
      ObjectMove(0, name, 0, t, p);
   if(st == OBJ_NEW || force)
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
  }

//+------------------------------------------------------------------+
//| BILDER: Labels, Haken und Tabelle als kleine Bitmaps             |
//| (Zeichenweise wie in "VuManChu-SMC-Kombi-v2")                    |
//+------------------------------------------------------------------+
struct SBild
  {
   string            key,res;
  };
SBild  g_img[];
double g_dpi=1.0;
int    g_resNr=0;

string ResName(const string teil) { return("::SL2_"+IntegerToString(g_resNr)+"_"+teil); }
uint   Argb(const color c,const int a=255) { return(((uint)a<<24)|((uint)ColorR(c)<<16)|((uint)ColorG(c)<<8)|(uint)ColorB(c)); }

//--- Schriftmaske (Deckung 0-255)
void Maske(const string txt,const int pt,uchar &m[],int &w,int &h)
  {
   TextSetFont(StringGetCharacter(txt,0)>0x2000 ? "Segoe UI Symbol" : "Trebuchet MS",-pt,0,0);
   uint a=0,b=0;
   TextGetSize(txt,a,b);
   w=(int)a+2;
   h=(int)MathMax(1,b);
   uint t[];
   ArrayResize(t,w*h);
   ArrayFill(t,0,w*h,0xFF000000);
   TextOut(txt,1,0,TA_LEFT|TA_TOP,t,w,h,0xFFFFFFFF,COLOR_FORMAT_XRGB_NOALPHA);
   ArrayResize(m,w*h);
   for(int j=w*h-1; j>=0; j--)
      m[j]=(uchar)((t[j]>>8)&0xFF);
  }

// art: 0 = Kasten unter der Kerze (Spitze oben), 1 = über der Kerze (Spitze unten), 2 = mittig ohne Spitze, 3 / 4 = nur Text unter / über
string Bild(const string txt,const color bg,const color fg,const int art,const int pt)
  {
   const string key=txt+"|"+IntegerToString((int)bg)+"|"+IntegerToString((int)fg)+"|"+IntegerToString(art)+"|"+IntegerToString(pt);
   for(int j=ArraySize(g_img)-1; j>=0; j--)
      if(g_img[j].key==key)
         return(g_img[j].res);
   uchar m[];
   int tw,th;
   Maske(txt,pt,m,tw,th);
   const bool ka=(art<=2);
   const int rx=(ka ? (int)MathRound(5*g_dpi) : 1),ry=(ka ? (int)MathRound(2*g_dpi) : 0);
   int W=tw+2*rx;
   W+=((W&1)==0 ? 1 : 0);
   const int bh=th+2*ry,sp=(art<=1 ? (int)MathRound(5*g_dpi) : 0),lu=(art==2 ? 0 : (int)MathRound(3*g_dpi));
   const int H=bh+sp+lu;
   const bool unter=(art==0 || art==3);
   const int by=(unter ? lu+sp : 0);
   uint p[];
   ArrayResize(p,W*H);
   ArrayInitialize(p,0);
   if(ka)
     {
      const double r=3.0*g_dpi,cx=(W-1)/2.0,cy=by+(bh-1)/2.0;
      for(int y=0; y<H; y++)
         for(int x=0; x<W; x++)
           {
            const double qx=MathAbs(x-cx)-(W/2.0-r),qy=MathAbs(y-cy)-(bh/2.0-r);
            const double ax=MathMax(qx,0.0),ay=MathMax(qy,0.0);
            double c=0.5-(MathSqrt(ax*ax+ay*ay)+MathMin(MathMax(qx,qy),0.0)-r);
            if(sp>0)
              {
               const double u=(unter ? y+0.5-(by-sp) : (bh+sp)-(y+0.5));
               if(u>0.0 && u<=sp+1.0)
                  c=MathMax(c,u-MathAbs(x-cx)+0.3);
              }
            if(c>0.0)
               p[y*W+x]=Argb(bg,(int)MathRound(255*MathMin(1.0,c)));
           }
     }
   const int ox=(W-tw)/2,oy=by+ry;
   for(int y=0; y<th; y++)
      for(int x=0; x<tw; x++)
        {
         const int v=m[y*tw+x];
         if(v==0)
            continue;
         const int i=(y+oy)*W+x+ox;
         p[i]=(ka ? Argb(Mix(fg,100-v*100/255,bg)) : Argb(fg,v));
        }
   const int n=ArraySize(g_img);
   ArrayResize(g_img,n+1,32);
   g_img[n].key=key;
   g_img[n].res=ResName("I"+IntegerToString(n));
   ResourceCreate(g_img[n].res,p,W,H,0,0,W,COLOR_FORMAT_ARGB_NORMALIZE);
   return(g_img[n].res);
  }

void DrawBild(const long id,const datetime t,const double p,const string res,const ENUM_ANCHOR_POINT anker,const string tip)
  {
   const string name=ObjName(id);
   const ENUM_OBJ_STATE st=Want(id,t,p,0,0.0);
   if(st==OBJ_NEW)
     {
      ObjectCreate(0,name,OBJ_BITMAP,0,t,p);
      CommonProps(name,false);
      ObjectSetInteger(0,name,OBJPROP_ANCHOR,anker);
      ObjectSetString(0,name,OBJPROP_BMPFILE,res);
      ObjectSetString(0,name,OBJPROP_TOOLTIP,tip);
     }
   else if(st==OBJ_MOVED)
      ObjectMove(0,name,0,t,p);
  }

//--- BUY / SELL, aussortierte Signale und Ergebnis der Boxen
void RenderSignale(void)
  {
   const int pt=10*MathMax(6,InpLabelSize);
   if(InpLabelShow)
     {
      int n=0;
      for(int i=ArraySize(g_sig)-1; i>=0 && n<MAX_DRAWINGS; i--)
        {
         const bool buy=(g_sig[i].dir==1);
         if(!g_sig[i].ok && !InpFWeg)
            continue;
         n++;
         const string res=(g_sig[i].ok ? Bild(buy ? "BUY" : "SELL",buy ? InpBuyColor : InpSellColor,buy ? clrBlack : clrWhite,buy ? 0 : 1,pt)
                           : Bild("✕",clrGray,clrGray,buy ? 3 : 4,pt+10));
         DrawBild(ObjId(g_sig[i].t,(g_sig[i].ok ? 60 : 62)+(buy ? 0 : 1)),g_sig[i].t,g_sig[i].y,res,buy ? ANCHOR_UPPER : ANCHOR_LOWER,g_sig[i].tip);
        }
     }
   if(!InpBoxShow)
      return;
   for(int i=ArraySize(g_tr)-1; i>=BoxAb(); i--)
     {
      if(!BoxSichtbar(i) || g_tr[i].res==0)
         continue;
      const bool gut=(g_tr[i].res==1);
      const string rr=DoubleToString(InpBoxRR,InpBoxRR==MathRound(InpBoxRR) ? 0 : 1);
      const int mitte=(g_tr[i].left+g_tr[i].right)/2;
      DrawBild(ObjId(g_tr[i].tSig,64),g_zeit[mitte],(g_tr[i].entry+(gut ? g_tr[i].tp : g_tr[i].sl))/2.0,
               Bild(gut ? "✓ "+rr+"R" : "✕ -1R",gut ? InpBoxTP : InpBoxSL,clrWhite,2,pt+5),ANCHOR_CENTER,
               (g_tr[i].dir==1 ? "Long " : "Short ")+DoubleToString(g_tr[i].entry,_Digits)+"\nStop "+DoubleToString(g_tr[i].sl,_Digits)+
               "\nZiel "+DoubleToString(g_tr[i].tp,_Digits));
     }
  }

int  BoxAb(void) { return((int)MathMax(0,ArraySize(g_tr)-MathMax(1,InpBoxMax))); }
bool BoxSichtbar(const int i)
  {
   if(g_tr[i].res==-1 && !InpBoxLoss)
      return(false);
   const int e=(g_tr[i].res==0 ? ArraySize(g_zeit)-1 : g_tr[i].right);
   return(InpBoxBars<=0 || e-g_tr[i].left<=InpBoxBars);
  }

//+------------------------------------------------------------------+
//| POSITIONS-BOXEN: durchsichtige Ebene hinter den Kerzen           |
//+------------------------------------------------------------------+
uint   g_px[];
int    g_pw=0,g_ph=0;
double g_sicht[6];                    // zuletzt gezeichneter Ausschnitt

void Pixel(const int x,const int y,const uint c)
  {
   if(x>=0 && y>=0 && x<g_pw && y<g_ph)
      g_px[y*g_pw+x]=c;
  }

void Flaeche(int x1,int y1,int x2,int y2,const color c,const int transp)
  {
   if(x1>x2) { const int z=x1; x1=x2; x2=z; }
   if(y1>y2) { const int z=y1; y1=y2; y2=z; }
   const uint rand=Argb(c,160);
   const double a=(100-MathMax(0,MathMin(100,transp)))/100.0;
   for(int y=(int)MathMax(0,y1); y<=MathMin(g_ph-1,y2); y++)
      for(int x=(int)MathMax(0,x1); x<=MathMin(g_pw-1,x2); x++)
        {
         if(y==y1 || y==y2 || x==x1 || x==x2)
           {
            g_px[y*g_pw+x]=rand;
            continue;
           }
         const uint   u=g_px[y*g_pw+x];
         const double b=(u>>24)/255.0,s=a+b*(1.0-a);
         const double q=(s>0.0 ? a/s : 0.0);
         g_px[y*g_pw+x]=((uint)MathRound(255*s)<<24)|((uint)MathRound(ColorR(c)*q+((u>>16)&0xFF)*(1.0-q))<<16)|
                        ((uint)MathRound(ColorG(c)*q+((u>>8)&0xFF)*(1.0-q))<<8)|(uint)MathRound(ColorB(c)*q+(u&0xFF)*(1.0-q));
        }
  }

void Gestrichelt(const double x1,const double y1,const double x2,const double y2,const uint c)
  {
   const int n=(int)MathMin(20000,MathMax(1.0,MathMax(MathAbs(x2-x1),MathAbs(y2-y1))));
   for(int j=0; j<=n; j++)
      if(j%8<5)
         Pixel((int)MathRound(x1+(x2-x1)*j/n),(int)MathRound(y1+(y2-y1)*j/n),c);
  }

void Boxen(const bool immer)
  {
   if(!InpBoxShow || InpOnlyCalc || !g_ready)
      return;
   const string name=g_prefix+"Boxen";
   double v[6];
   v[0]=(double)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS);
   v[1]=(double)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
   v[2]=(double)ChartGetInteger(0,CHART_FIRST_VISIBLE_BAR);
   v[3]=(double)ChartGetInteger(0,CHART_SCALE);
   v[4]=ChartGetDouble(0,CHART_PRICE_MAX);
   v[5]=ChartGetDouble(0,CHART_PRICE_MIN);
   bool gleich=!immer;
   for(int j=0; j<6; j++)
     {
      if(v[j]!=g_sicht[j])
         gleich=false;
      g_sicht[j]=v[j];
     }
   if(gleich)
      return;
   g_pw=(int)v[0];
   g_ph=(int)v[1];
   const int nz=ArraySize(g_zeit);
   if(g_pw<10 || g_ph<10 || v[4]<=v[5] || nz==0)
      return;
   ArrayResize(g_px,g_pw*g_ph);
   ArrayInitialize(g_px,0);
   const int bw=1<<(int)v[3],anker=(int)MathMax(0,MathMin(nz-1,nz-1-(int)v[2]+(int)ChartGetInteger(0,CHART_VISIBLE_BARS)/2));
   // Anker ist eine Kerze mitten im Bild: Für halb verdeckte Kerzen am Rand liefert MT5 keine brauchbare Position
   int x0=0,y0=0;
   if(!ChartTimePriceToXY(0,0,g_zeit[anker],(v[4]+v[5])/2.0,x0,y0))
      return;
   const double f=(g_ph-1)/(v[4]-v[5]);
   const uint   strich=Argb(Luminance(g_bg)<128.0 ? clrWhite : clrBlack,200);
   for(int i=BoxAb(); i<ArraySize(g_tr); i++)
     {
      if(!BoxSichtbar(i))
         continue;
      const int e=(g_tr[i].res==0 ? nz-1 : g_tr[i].right);
      const int xa=x0+(g_tr[i].left-anker)*bw,xb=x0+(MathMax(e,g_tr[i].left+1)-anker)*bw;
      if(xb<0 || xa>=g_pw)
         continue;
      const double ye=(v[4]-g_tr[i].entry)*f,ys=(v[4]-g_tr[i].sl)*f,yt=(v[4]-g_tr[i].tp)*f;
      Flaeche(xa,(int)MathRound(ye),xb,(int)MathRound(yt),InpBoxTP,InpBoxTransp);
      Flaeche(xa,(int)MathRound(ye),xb,(int)MathRound(ys),InpBoxSL,InpBoxTransp);
      if(g_tr[i].res!=0)
         Gestrichelt(xa,ye,xb,g_tr[i].res==1 ? yt : ys,strich);
     }
   const string res=ResName("B");
   ResourceCreate(res,g_px,g_pw,g_ph,0,0,g_pw,COLOR_FORMAT_ARGB_NORMALIZE);
   if(ObjectFind(0,name)<0)
     {
      ObjectCreate(0,name,OBJ_BITMAP_LABEL,0,0,0);
      CommonProps(name,true);
      ObjectSetInteger(0,name,OBJPROP_XDISTANCE,0);
      ObjectSetInteger(0,name,OBJPROP_YDISTANCE,0);
     }
   ObjectSetString(0,name,OBJPROP_BMPFILE,res);
  }

//+------------------------------------------------------------------+
//| BACKTEST-TABELLE mit Knopf zum Minimieren                        |
//+------------------------------------------------------------------+
bool   g_klein=false;
string g_zelle[];                     // Zeile * 6 + Spalte
color  g_zellFarbe[];
int    g_zeilen=0;

string KnopfName(void) { return("SMCLite2.Tab."+IntegerToString(ChartID())); }

void Zeile(const string a,const string b,const string c,const string d,const string e,const string f,const color fe,const color ff,const color fa)
  {
   const int n=g_zeilen*6;
   ArrayResize(g_zelle,n+6);
   ArrayResize(g_zellFarbe,n+6);
   g_zelle[n]=a; g_zelle[n+1]=b; g_zelle[n+2]=c; g_zelle[n+3]=d; g_zelle[n+4]=e; g_zelle[n+5]=f;
   for(int j=0; j<4; j++)
      g_zellFarbe[n+j]=fa;
   g_zellFarbe[n+4]=fe;
   g_zellFarbe[n+5]=ff;
   g_zeilen++;
  }

void ZeileWerte(const string titel,const int n,const int win,const double sum,const double fee,const color fa)
  {
   const color gr=C'38,222,129',ro=C'255,92,92';
   Zeile(titel,IntegerToString(n),IntegerToString(win),n>0 ? DoubleToString(100.0*win/n,1)+" %" : "-",
         DoubleToString(sum,1),DoubleToString(sum-fee,1),sum>=0.0 ? gr : ro,sum-fee>=0.0 ? gr : ro,fa);
  }

string SignalName(void)
  {
   switch(InpSignal)
     {
      case SIG_ABPRALL:   return("Zonen-Abpraller");
      case SIG_BOS:       return("BOS");
      case SIG_RUECKLAUF: return("BOS + Rücklauf");
      case SIG_STRUKTUR:  return("Abpraller + Struktur");
      case SIG_KOMBI:     return("Abpraller oder BOS");
      default:            break;
     }
   return("Signale aus");
  }

string StopName(void)
  {
   switch(InpSlArt)
     {
      case SL_ZONE:  return("hinter der Zone");
      case SL_ATR:   return(DoubleToString(InpSlAtr,1)+" ATR");
      case SL_KERZE: return("Signalkerze");
      default:       break;
     }
   return("Swing "+IntegerToString(InpSlSwing));
  }

void Tabelle(void)
  {
   const string name=g_prefix+"Tab",knopf=g_prefix+"TabKnopf";
   if(!InpTabShow || InpOnlyCalc || InpSignal==SIG_AUS)
      return;
   const color weiss=C'222,226,236',gelb=C'255,214,0',kopf=C'178,184,200';
   g_zeilen=0;
   string fuss="";
   if(!g_klein)
     {
      Zeile("RR","Trades","Gewinner","Winrate","Summe R","mit Gebühr",kopf,kopf,kopf);
      const int box=ArraySize(g_rr)-1;
      for(int j=0; j<box; j++)
         ZeileWerte("1:"+DoubleToString(g_rr[j],g_rr[j]==MathRound(g_rr[j]) ? 0 : 1),g_rN[j],g_rWin[j],g_rSum[j],g_rFee[j],weiss);
      const string rr=" 1:"+DoubleToString(g_rr[box],g_rr[box]==MathRound(g_rr[box]) ? 0 : 1);
      ZeileWerte("Boxen"+rr,g_rN[box],g_rWin[box],g_rSum[box],g_rFee[box],gelb);
      ZeileWerte("nur BUY",g_lsN[0],g_lsWin[0],g_lsSum[0],g_lsFee[0],weiss);
      ZeileWerte("nur SELL",g_lsN[1],g_lsWin[1],g_lsSum[1],g_lsFee[1],weiss);
      for(int j=0; j<5; j++)
         if(g_fEin[j])
            fuss+=(fuss=="" ? "" : ", ")+FilterName(j);
      if(g_fSoll<g_fAktiv)
         fuss+=" (mind. "+IntegerToString(g_fSoll)+" von "+IntegerToString(g_fAktiv)+")";
      if(InpF6Pct>0.0)
         fuss+=(fuss=="" ? "" : ", ")+"Stop ab "+DoubleToString(InpF6Pct,2)+" %";
      fuss="Filter: "+(fuss=="" ? "aus" : fuss);
     }
   const string titel=(g_klein ? "SMC Lite V2" : "SMC Lite V2 | "+SignalName()+" | Stop: "+StopName());
   TextSetFont("Trebuchet MS",-10*MathMax(6,InpTabSize),0,0);
   uint a=0,b=0;
   int bs[6]={0,0,0,0,0,0};
   for(int j=0; j<g_zeilen*6; j++)
     {
      TextGetSize(g_zelle[j],a,b);
      bs[j%6]=MathMax(bs[j%6],(int)a+(int)MathRound(18*g_dpi));
     }
   int W=0;
   for(int j=0; j<6; j++)
      W+=bs[j];
   TextGetSize(titel,a,b);
   const int zh=(int)b+(int)MathRound(6*g_dpi),kn=zh-(int)MathRound(4*g_dpi);
   int w=MathMax(W,(int)a+zh+(int)MathRound(20*g_dpi));
   if(fuss!="")
     {
      TextGetSize(fuss,a,b);
      w=MathMax(w,(int)a+(int)MathRound(14*g_dpi));
     }
   if(g_zeilen>0)
      for(int j=0; j<6; j++)
         bs[j]+=(w-W)/6;
   const int h=zh*(1+g_zeilen+(fuss=="" ? 0 : 1))+1;
   uint p[];
   ArrayResize(p,w*h);
   ArrayInitialize(p,0xFF131722);
   const uint linie=0xFF434651;
   for(int z=0; z<=h/zh; z++)
      for(int x=0; x<w; x++)
         p[MathMin(h-1,z*zh)*w+x]=linie;
   for(int y=0; y<h; y++)
     {
      p[y*w]=linie;
      p[y*w+w-1]=linie;
     }
   const int mitteY=zh/2;
   TextOut(titel,(w-zh)/2,mitteY,TA_CENTER|TA_VCENTER,p,w,h,Argb(weiss),COLOR_FORMAT_XRGB_NOALPHA);
   for(int z=0; z<g_zeilen; z++)
     {
      int x=0;
      for(int s=0; s<6; s++)
        {
         TextOut(g_zelle[z*6+s],x+bs[s]/2,(z+1)*zh+mitteY,TA_CENTER|TA_VCENTER,p,w,h,Argb(g_zellFarbe[z*6+s]),COLOR_FORMAT_XRGB_NOALPHA);
         x+=bs[s];
        }
     }
   if(fuss!="")
      TextOut(fuss,w/2,(g_zeilen+1)*zh+mitteY,TA_CENTER|TA_VCENTER,p,w,h,Argb(kopf),COLOR_FORMAT_XRGB_NOALPHA);
   ResourceCreate(ResName("T"),p,w,h,0,0,w,COLOR_FORMAT_XRGB_NOALPHA);

   uint q[];
   ArrayResize(q,kn*kn);
   ArrayInitialize(q,0xFF2A2E39);
   for(int y=0; y<kn; y++)
      for(int x=0; x<kn; x++)
        {
         const bool rand=(x==0 || y==0 || x==kn-1 || y==kn-1);
         const bool strich=(x>=kn/4 && x<kn-kn/4 && MathAbs(y-kn/2)<1);
         const bool senk=(g_klein && y>=kn/4 && y<kn-kn/4 && MathAbs(x-kn/2)<1);
         if(rand || strich || senk)
            q[y*kn+x]=(rand ? 0xFF787B86 : 0xFFFFFFFF);
        }
   ResourceCreate(ResName("K"),q,kn,kn,0,0,kn,COLOR_FORMAT_XRGB_NOALPHA);

   const int cw=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS),ch=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS);
   const int ab=(int)MathRound(8*g_dpi);
   const int x=(InpTabPos==POS_OL || InpTabPos==POS_UL ? ab : (int)MathMax(0,cw-w-ab));
   const int y=(InpTabPos==POS_OL ? ab*3 : InpTabPos==POS_OR ? ab : (int)MathMax(0,ch-h-ab));
   Schild(name,ResName("T"),x,y,"SL und TP in derselben Kerze zählen als Verlust. Rückrechnung, keine Vorhersage.");
   Schild(knopf,ResName("K"),x+w-kn-(int)MathRound(3*g_dpi),y+(zh-kn)/2+1,g_klein ? "Tabelle öffnen" : "Minimieren");
  }

void Schild(const string name,const string res,const int x,const int y,const string tip)
  {
   if(ObjectFind(0,name)<0)
     {
      ObjectCreate(0,name,OBJ_BITMAP_LABEL,0,0,0);
      CommonProps(name,false);
      ObjectSetInteger(0,name,OBJPROP_ZORDER,10);
     }
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetString(0,name,OBJPROP_BMPFILE,"");
   ObjectSetString(0,name,OBJPROP_BMPFILE,res);
   ObjectSetString(0,name,OBJPROP_TOOLTIP,tip);
  }

//+------------------------------------------------------------------+
//| Zeichnen: fehlende Objekte anlegen, überholte löschen            |
//+------------------------------------------------------------------+
void Render(const bool recolor)
  {
   const color bg    = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   const bool  force = (recolor || bg != g_bg);
   g_bg       = bg;
   g_newCount = 0;

   RenderZones(g_view.supply,  1, force);
   RenderZones(g_view.demand, -1, force);

   // BOS-Linien
   for(int i = 0; i < ArraySize(g_view.bos); i++)
     {
      const bool  sup  = (g_view.bos[i].type == 1);
      const int   kind = (sup ? K_BOS_SUPPLY : K_BOS_DEMAND);
      const color line = Mix(Readable(sup ? InpSupplyOutline : InpDemandOutline),
                             sup ? InpSupplyOutTr : InpDemandOutTr, g_bg);
      DrawLine(ObjId(g_view.bos[i].tLeft, kind), g_view.bos[i].tLeft, g_view.bos[i].price,
               g_view.bos[i].tRight, g_view.bos[i].price, line, 1, true, force);
      DrawText(ObjId(g_view.bos[i].tLeft, kind + 1), g_view.bos[i].tMid, g_view.bos[i].price,
               "BOS", ANCHOR_CENTER, InpFontSize, Readable(InpBosColor), force);
     }

   // HH / LH / HL / LL
   if(InpShowSwings)
      for(int i = 0; i < ArraySize(g_view.swings); i++)
        {
         const bool   top  = (g_view.swings[i].type == 1);
         const string text = (top ? (g_view.swings[i].higher ? "HH" : "LH")
                              : (g_view.swings[i].higher ? "HL" : "LL"));
         DrawText(ObjId(g_view.swings[i].t, top ? K_SWING_HIGH : K_SWING_LOW),
                  g_view.swings[i].t, g_view.swings[i].price, text,
                  top ? ANCHOR_LOWER : ANCHOR_UPPER, (int)MathMax(6, InpFontSize - 1),
                  Readable(InpSwingColor), force);
        }

   // ZigZag
   if(InpShowZigZag)
      for(int i = 0; i < ArraySize(g_view.zigs); i++)
        {
         const datetime tH = g_view.zigs[i].tHigh;
         const datetime tL = g_view.zigs[i].tLow;
         if(tH == 0 || tL == 0)
            continue;                       // allererste Linie hat noch keinen Gegenpunkt
         const int kind = K_ZIGZAG + (tH < tL ? 0 : (tH > tL ? 1 : 2));
         DrawLine(ObjId(MathMin(tH, tL), kind), tH, g_view.zigs[i].pHigh, tL, g_view.zigs[i].pLow,
                  Readable(InpZigZagColor), 2, false, force);
        }

   RenderSignale();
   CommitObjects();
   Boxen(true);
   Tabelle();
   PlaceTexts();
   ChartRedraw();
  }

void RenderZones(const SZone &zones[], const int type, const bool force)
  {
   const bool  sup    = (type == 1);
   const int   base   = (sup ? 10 : 20);
   const color fill   = Mix(Readable(sup ? InpSupplyColor : InpDemandColor),
                            sup ? InpSupplyTransp : InpDemandTransp, g_bg);
   const color border = Mix(Readable(sup ? InpSupplyOutline : InpDemandOutline),
                            sup ? InpSupplyOutTr : InpDemandOutTr, g_bg);
   const color text   = Readable(InpPoiColor);
   const color poi    = Mix(text, InpPoiTransp, fill);

   for(int i = g_history - 1; i >= 0; i--)
     {
      if(!zones[i].active)
         continue;
      const datetime t = zones[i].tLeft;
      DrawRect(ObjId(t, base + K_FILL), t, zones[i].top, g_rightTime, zones[i].bottom, fill, true, force);
      DrawRect(ObjId(t, base + K_OUTLINE), t, zones[i].top, g_rightTime, zones[i].bottom, border, false, force);
      DrawLine(ObjId(t, base + K_POILINE), t, zones[i].poi, g_rightTime, zones[i].poi, poi, 1, true, force);
      DrawText(ObjId(t, base + K_ZONETEXT), t, zones[i].poi, sup ? "SUPPLY" : "DEMAND",
               ANCHOR_CENTER, InpFontSize, text, force);
      DrawText(ObjId(t, base + K_POITEXT), t, zones[i].poi, "POI", ANCHOR_LEFT, InpFontSize, text, force);
     }
  }

//+------------------------------------------------------------------+
//| Zonentexte im sichtbaren Teil der Zone ausrichten                |
//| (TradingView: SUPPLY/DEMAND mittig, POI links)                   |
//+------------------------------------------------------------------+
void PlaceTexts()
  {
   const int first = (int)ChartGetInteger(0, CHART_FIRST_VISIBLE_BAR);
   const int width = (int)ChartGetInteger(0, CHART_WIDTH_IN_BARS);
   PlaceZoneTexts(g_view.supply, 10, first, first - width + 1);
   PlaceZoneTexts(g_view.demand, 20, first, first - width + 1);
  }

void PlaceZoneTexts(const SZone &zones[], const int base, const int leftShift, const int rightShift)
  {
   for(int i = 0; i < g_history; i++)
     {
      if(!zones[i].active)
         continue;
      const datetime t    = zones[i].tLeft;
      const int      from = (int)MathMin(iBarShift(_Symbol, _Period, t), leftShift);
      const int      mid  = (from > rightShift ? (int)MathFloor((from + rightShift) / 2.0) : from);
      ObjectMove(0, ObjName(ObjId(t, base + K_ZONETEXT)), 0, ShiftToTime(mid), zones[i].poi);
      ObjectMove(0, ObjName(ObjId(t, base + K_POITEXT)), 0, ShiftToTime(from), zones[i].poi);
     }
  }

datetime ShiftToTime(const int shift)
  {
   if(shift >= 0)
      return(iTime(_Symbol, _Period, shift));
   return(iTime(_Symbol, _Period, 0) + (datetime)((long)(-shift) * PeriodSeconds()));
  }

//+------------------------------------------------------------------+
//| Scrollen und Zoomen: Zonentexte nachführen                       |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(!g_ready || InpOnlyCalc)
      return;
   if(id == CHARTEVENT_OBJECT_CLICK && (sparam == g_prefix + "TabKnopf" || (g_klein && sparam == g_prefix + "Tab")))
     {
      g_klein = !g_klein;
      GlobalVariableSet(KnopfName(), g_klein ? 1.0 : 0.0);
      Tabelle();
      ChartRedraw();
      return;
     }
   if(id != CHARTEVENT_CHART_CHANGE)
      return;
   PlaceTexts();
   Boxen(false);
   Tabelle();
   ChartRedraw();
  }
//+------------------------------------------------------------------+
