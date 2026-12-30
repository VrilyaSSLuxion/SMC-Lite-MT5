//+------------------------------------------------------------------+
//|                                                   SMCLite_v1.mq5 |
//|  MQL5-Portierung des TradingView-Indikators                      |
//|  "FluidTrades - SMC Lite"  (Pine Script v5, © Pmgjiv)            |
//|                                                                  |
//|  This source code is subject to the terms of the Mozilla Public  |
//|  License 2.0 at https://mozilla.org/MPL/2.0/                     |
//+------------------------------------------------------------------+
#property copyright "Original © Pmgjiv (MPL 2.0) - MQL5-Portierung"
#property link      "https://mozilla.org/MPL/2.0/"
#property version   "1.00"
#property description "FluidTrades - SMC Lite für MT5"
#property description "Supply-/Demand-Zonen mit POI, BOS, HH/LH/HL/LL und ZigZag"
#property indicator_chart_window
#property indicator_buffers 0
#property indicator_plots   0

//+------------------------------------------------------------------+
//| Einstellungen                                                    |
//+------------------------------------------------------------------+
enum ENUM_CALC_MODE
  {
   CALC_LIVE   = 0,   // Wie TradingView (laufende Kerze zählt mit)
   CALC_CLOSED = 1    // Nur geschlossene Kerzen (nichts verschwindet wieder)
  };

input group "=== Berechnung ==="
input int            InpSwingLength   = 10;          // Swing High/Low Länge (1-50)
input int            InpHistory       = 20;          // Anzahl Zonen je Seite (5-50)
input double         InpBoxWidth      = 2.5;         // Supply/Demand Zonenhöhe (1-10)
input ENUM_CALC_MODE InpCalcMode      = CALC_LIVE;   // Auswertung
input int            InpMaxBars       = 20000;       // Max. Kerzen berechnen (0 = alle)

input group "=== Anzeige ==="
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
input string         InpPrefix        = "SMCLite";   // Objekt-Präfix (bei 2x im selben Chart ändern)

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

   g_prefix = InpPrefix + "_" + _Symbol + "_" + IntegerToString(PeriodSeconds()) + "_";
   g_ready  = false;
   g_next   = 0;
   g_hash   = 0;
   ArrayResize(g_ids, 0);
   ArrayResize(g_sigs, 0);
   ObjectsDeleteAll(0, g_prefix);

   IndicatorSetString(INDICATOR_SHORTNAME, "SMC Lite (" + IntegerToString(g_swing) + ")");
   EventSetTimer(1);
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   ObjectsDeleteAll(0, g_prefix);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Für geänderte Hintergrundfarben schickt MT5 kein Ereignis        |
//+------------------------------------------------------------------+
void OnTimer()
  {
   if(g_ready && (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND) != g_bg)
      Render(true);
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

   const int live = rates_total - 1;      // Index der laufenden Kerze

   // Neuberechnung beim Start und wenn sich die Historie verschoben hat
   bool full = (prev_calculated <= 0 || !g_ready || g_next < 1 || g_next > live ||
                time[g_next - 1] != g_lastClosed);
   if(full)
     {
      ResetState(g_state);
      g_begin = (InpMaxBars > 0 ? (int)MathMax(0, rates_total - MathMax(InpMaxBars, 2 * g_swing + ATR_LEN)) : 0);
      g_next  = g_begin;
     }

   bool changed = full;
   for(; g_next < live; g_next++)
     {
      ProcessBar(g_state, g_next, time, high, low, close);
      changed = true;
     }
   g_lastClosed = time[g_next - 1];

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
  }

//+------------------------------------------------------------------+
//| Eine Kerze verarbeiten (entspricht einem Pine-Skriptdurchlauf)   |
//+------------------------------------------------------------------+
void ProcessBar(SState &s, const int i, const datetime &time[], const double &high[],
                const double &low[], const double &close[])
  {
   UpdateAtr(s, i, high, low, close);

   const int c = i - g_swing;                         // Mitte des Pivot-Fensters
   if(c - g_swing >= g_begin)
     {
      bool pivotHigh, pivotLow, isMax, isMin;
      CheckExtremes(c, high, low, pivotHigh, pivotLow, isMax, isMin);

      // Neues Swing High, sonst neues Swing Low (else-if wie im Original)
      if(pivotHigh)
        {
         AddSwing(s, 1, high[c], time[c], high[c] >= s.lastSwingHigh);
         s.lastSwingHigh = high[c];
         AddZone(s.supply, 1, high[c], s.atr, c, time[c]);
        }
      else if(pivotLow)
        {
         AddSwing(s, -1, low[c], time[c], low[c] >= s.lastSwingLow);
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

   CommitObjects();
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
   if(id != CHARTEVENT_CHART_CHANGE || !g_ready)
      return;
   PlaceTexts();
   ChartRedraw();
  }
//+------------------------------------------------------------------+
