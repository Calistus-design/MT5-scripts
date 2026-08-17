//+------------------------------------------------------------------+
//| MultiTimeframeReplay.mq5                                         |
//| Multi-chart replay driven by smallest TF among attached charts   |
//| Uses MT5 history on charts. Master chart acts as controller.     |
//+------------------------------------------------------------------+
#property strict
#property version "1.0"

#include <WinUser32.mqh> // only if you later want special window handling (optional)

// ---------- User inputs ----------
enum ENUM_MODE { MODE_MASTER = 0, MODE_SLAVE = 1 };
input ENUM_MODE Input_ChartMode     = MODE_MASTER;        // Controller (keyboard) = MASTER
input string    SyncGroup           = "A";               // group name (must match across charts)
input datetime  ReplayStart         = D'2024.01.01 00:00';// Replay start time (set before starting)
input datetime  ReplayEnd           = 0;                 // 0 = until last available bar
input int       ReplaySpeedMs       = 600;               // initial ms per base-candle (lower = faster)
input bool      NavigateOnBroadcast = true;              // receiving charts auto-navigate
input bool      AutoDetectTFs       = true;              // EA auto-registers its TF to global list
// ---------- Visuals ----------
input color     CursorColor         = clrWhite;
input ENUM_LINE_STYLE CursorStyle  = STYLE_DOT;
input int       CursorWidth         = 1;
input color     GhostColor          = clrSilver;         // color used when showing broadcast (optional)

// ---------- Internal globals (not user inputs) ----------
string GV_PREFIX_TF;        // global variable prefix for TF registrations
string GV_REPLAY_TIME;      // global variable name for current replay time
string GV_REPLAY_STATE;     // "RUNNING"/"PAUSED" etc
string GV_REPLAY_STEP;      // current integer step index (optional)

int    base_tf_seconds = 0;       // smallest TF seconds discovered
int    base_period_enum = 0;      // ENUM_TIMEFRAMES for base TF
bool   replay_running = false;
ulong  replay_step = 0;           // step counter since ReplayStart (0 = first base candle at ReplayStart)
int    speed_ms = 600;            // current speed in ms
datetime current_replay_time = 0;
datetime actual_replay_end_time = 0;

// helper: unique id for this chart registration
string ChartRegName()
{
   // include chart id so multiple charts from same symbol are unique
   return IntegerToString(ChartID());
}

// ---------- Helper: map seconds -> PERIOD enum (covers common TFs) ----------
int SecondsToPeriodEnum(int seconds)
{
   switch(seconds)
   {
      case 60:    return PERIOD_M1;
      case 180:   return PERIOD_M3;
      case 300:   return PERIOD_M5;
      case 600:   return PERIOD_M10;
      case 900:   return PERIOD_M15;
      case 1200:  return PERIOD_M20; // some builds; safe fallback
      case 1800:  return PERIOD_M30;
      case 3600:  return PERIOD_H1;
      case 7200:  return PERIOD_H2;
      case 14400: return PERIOD_H4;
      case 86400: return PERIOD_D1;
      case 604800:return PERIOD_W1;
      default:    return 0; // unknown
   }
}

// ---------- Utility: write this chart's TF to a global variable so master can enumerate ----------
void RegisterThisChartTF()
{
   string name = "Replay.TF." + SyncGroup + "." + ChartRegName();
   int secs = PeriodSeconds();
   GlobalVariableSet(name, secs);
}

// ---------- Utility: remove registration on deinit ----------
void UnregisterThisChartTF()
{
   string name = "Replay.TF." + SyncGroup + "." + ChartRegName();
   if(GlobalVariableCheck(name)) GlobalVariableDelete(name);
}

// ---------- Find smallest TF seconds by scanning global variables ----------
int FindSmallestTFSeconds()
{
   int total = GlobalVariablesTotal();
   int min_secs = INT_MAX;
   string prefix = "Replay.TF." + SyncGroup + ".";
   for(int i=0;i<total;i++)
   {
      string gvname = GlobalVariableName(i);
      if(StringFind(gvname,prefix,0) == 0)
      {
         double v = GlobalVariableGet(gvname);
         if(v > 0 && (int)v < min_secs) min_secs = (int)v;
      }
   }
   if(min_secs==INT_MAX) return 0;
   return min_secs;
}

// ---------- Convert step index -> datetime for base TF ----------
datetime StepToTime(datetime start, ulong step, int base_seconds)
{
   // Each step corresponds to a base TF bar starting at start + step*base_seconds
   return (datetime)(start + (long)step * base_seconds);
}

// ---------- Broadcast the replay time to all charts via GV ----------
void BroadcastReplayTime(datetime t, ulong step)
{
   // Write the time and step index so receivers can react
   GlobalVariableSet(GV_REPLAY_TIME, (double)t);
   GlobalVariableSet(GV_REPLAY_STEP, (double)step);
   // Also set a state flag if desired
}

// ---------- Helper: compute last available time for base TF using iTime (use chart symbol) ----------
datetime GetLastAvailableBaseTime(int basePeriodEnum)
{
   // return last closed bar time for base TF
   datetime t = iTime(_Symbol, basePeriodEnum, 1); // index 1 is last closed bar
   if(t==0) t = iTime(_Symbol, basePeriodEnum, 0); // fallback
   return t;
}

// ---------- Position chart so that the bar at 't' is on the right edge ----------
// This uses iBarShift for the chart's own period.
void NavigateChartToTime(datetime t)
{
   int bar_index = iBarShift(_Symbol, _Period, t, false);
   if(bar_index < 0) return;
   // Move chart so that bar_index is shown at rightmost candle
   ChartNavigate(0, CHART_END, -bar_index);
}

// ---------- Draw cursor lines (vertical snapped to candle start; horizontal free) ----------
string CursorVName() { return "Replay.Cursor.V." + SyncGroup + "." + ChartRegName(); }
string CursorHName() { return "Replay.Cursor.H." + SyncGroup + "." + ChartRegName(); }

void CreateOrMoveVLine(datetime t)
{
   string name = CursorVName();
   // recreate to avoid OBJ_VLINE ObjectMove quirks
   ObjectDelete(0, name);
   if(!ObjectCreate(0, name, OBJ_VLINE, 0, t, 0))
   {
      // ignore
      return;
   }
   ObjectSetInteger(0, name, OBJPROP_COLOR, CursorColor);
   ObjectSetInteger(0, name, OBJPROP_STYLE, CursorStyle);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, CursorWidth);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ChartRedraw();
}

void CreateHLineIfMissing()
{
   string name = CursorHName();
   if(ObjectFind(0, name) < 0)
   {
      ObjectDelete(0, name);
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, SymbolInfoDouble(_Symbol,SYMBOL_BID));
      ObjectSetInteger(0, name, OBJPROP_COLOR, CursorColor);
      ObjectSetInteger(0, name, OBJPROP_STYLE, CursorStyle);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, CursorWidth);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
   }
}

void MoveHLine(double price)
{
   string name = CursorHName();
   CreateHLineIfMissing();
   ObjectSetDouble(0, name, OBJPROP_PRICE, price);
   ChartRedraw();
}

// ---------- STATE for master replay ----------
ulong play_current_step = 0;
ulong play_max_steps = 0;
int   play_base_seconds = 0;
int   play_base_period_enum = 0;
datetime play_start_time = 0;
datetime play_end_time = 0;

// ---------- OnInit ----------
int OnInit()
{
   // GV names
   GV_PREFIX_TF = "Replay.TF." + SyncGroup + ".";
   GV_REPLAY_TIME = "Replay.Time." + SyncGroup;
   GV_REPLAY_STEP = "Replay.Step." + SyncGroup;
   GV_REPLAY_STATE = "Replay.State." + SyncGroup;

   // register this chart TF
   if(AutoDetectTFs) RegisterThisChartTF();

   // Make sure cursor objects exist for interactivity
   CreateHLineIfMissing();

   // If we are master, we should discover base TF (smallest) by scanning global vars
   if(Input_ChartMode == MODE_MASTER)
   {
      // speed_ms initial
      speed_ms = MathMax(50, ReplaySpeedMs);
      // find smallest TF among registered charts (retry a few times if other EAs not yet registered)
      int tries = 6;
      int found_secs = 0;
      for(int i=0;i<tries;i++)
      {
         found_secs = FindSmallestTFSeconds();
         if(found_secs > 0) break;
         Sleep(200);
      }
      if(found_secs <= 0)
      {
         // fallback to this chart's TF
         found_secs = PeriodSeconds();
      }
      play_base_seconds = found_secs;
      play_base_period_enum = SecondsToPeriodEnum(found_secs);
      if(play_base_period_enum == 0) // if unknown mapping, default to M1
      {
         play_base_period_enum = PERIOD_M1;
         play_base_seconds = 60;
      }

      // compute start and end
      play_start_time = ReplayStart;
      if(play_start_time==0) play_start_time = iTime(_Symbol, play_base_period_enum, 1); // fallback
      if(ReplayEnd==0) play_end_time = GetLastAvailableBaseTime(play_base_period_enum);
      else play_end_time = ReplayEnd;

      if(play_end_time < play_start_time) play_end_time = GetLastAvailableBaseTime(play_base_period_enum);

      // compute total number of steps (approx)
      // steps = floor((end - start)/base_seconds) + 1
      long span = (long)(play_end_time - play_start_time);
      if(span < 0) span = 0;
      play_max_steps = (ulong)(span / play_base_seconds) + 1;
      play_current_step = 0;
      play_running:; // label for clarity
      PrintFormat("Replay MASTER initialized. Base TF = %d sec (enum %d). Start=%s End=%s Steps=%d",
                  play_base_seconds, play_base_period_enum, TimeToString(play_start_time), TimeToString(play_end_time), (int)play_max_steps);
   }
   else
   {
      // slave: set up timer to poll GV
      EventSetMillisecondTimer(MathMax(150, ReplaySpeedMs/2));
   }

   return(INIT_SUCCEEDED);
}

// ---------- OnDeinit ----------
void OnDeinit(const int reason)
{
   // remove registration
   UnregisterThisChartTF();

   // clear timers
   EventKillTimer();

   // optionally remove objects? keep them for user
}

// ---------- OnTimer ----------
void OnTimer()
{
   // Timer handles:
   // - If master and replay running: advance step and broadcast time
   // - If slave: check GV replay time and navigate accordingly

   // SLAVE behavior: respond to broadcasted time
   if(Input_ChartMode != MODE_MASTER)
   {
      if(!GlobalVariableCheck(GV_REPLAY_TIME)) return;
      double t = GlobalVariableGet(GV_REPLAY_TIME);
      if(t <= 0) return;
      datetime tv = (datetime)t;
      if(tv == current_replay_time) return; // no change
      current_replay_time = tv;
      // move ghost/broadcast or navigate
      // compute corresponding bar on this chart's timeframe and navigate
      int bar_index = iBarShift(_Symbol, _Period, current_replay_time, false);
      if(bar_index >= 0 && NavigateOnBroadcast)
      {
         ChartNavigate(0, CHART_END, -bar_index);
      }
      // Optionally draw or move cursor lines on slaves to match the broadcast time/price
      // We'll set vertical line to snapped time (on slave TF)
      datetime snapT = (datetime)((current_replay_time / PeriodSeconds()) * PeriodSeconds()); // snap to THIS chart TF
      CreateOrMoveVLine(snapT);
      // horizontal broadcast price is stored in Replay.Step? we wrote only time; but master broadcasts time only
      // if needed we can also store price via GV_REPLAY_PRICE; for now we only navigate
      return;
   }

   // MASTER behavior: if replay_running, advance per speed_ms
   // We'll use a millisecond timer: when replay_running true, this OnTimer will be called every speed_ms
   static datetime last_tick_time = 0;
   if(Input_ChartMode == MODE_MASTER)
   {
      // If not running, nothing to do here
      if(!replay_running) return;

      // Advance by one step if we haven't reached max
      if(play_current_step >= play_max_steps) // reached end
      {
         replay_running = false;
         GlobalVariableSet(GV_REPLAY_STATE, 0); // stopped
         Print("Replay finished.");
         return;
      }

      // compute time for this step
      datetime stepTime = StepToTime(play_start_time, play_current_step, play_base_seconds);
      // broadcast
      BroadcastReplayTime(stepTime, play_current_step);
      // Also update controller view (navigate this chart)
      int bidx = iBarShift(_Symbol, _Period, stepTime, false);
      if(bidx >= 0 && NavigateOnBroadcast)
      {
         ChartNavigate(0, CHART_END, -bidx);
      }
      // update controller cursor lines
      // vertical snapped to controller TF
      datetime snapT = (datetime)((stepTime / PeriodSeconds()) * PeriodSeconds());
      CreateOrMoveVLine(snapT);
      // For horizontal, we can set to candle close of base tf on symbol for controller timeframe:
      int base_idx = iBarShift(_Symbol, play_base_period_enum, stepTime, false);
      double base_close = 0.0;
      if(base_idx >= 0) base_close = iClose(_Symbol, play_base_period_enum, base_idx);
      if(base_close != 0.0) MoveHLine(base_close);

      // increment step for next timer tick
      play_current_step++;

      return;
   }
}

// ---------- Keyboard & mouse events ----------
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   int subwin; datetime t; double price;
   // mouse move: update cursor lines for this chart
   if(id == CHARTEVENT_MOUSE_MOVE)
   {
      if(ChartXYToTimePrice(0, (int)lparam, (int)dparam, subwin, t, price))
      {
         datetime snap = (datetime)((t / PeriodSeconds()) * PeriodSeconds());
         CreateOrMoveVLine(snap);
         MoveHLine(price);
      }
      return;
   }

   // click: if master, do nothing except maybe move cursor; replay control uses keyboard
   if(id == CHARTEVENT_CLICK)
   {
      if(ChartXYToTimePrice(0, (int)lparam, (int)dparam, subwin, t, price))
      {
         // optional: set immediate cursor on click
         datetime snap = (datetime)((t / PeriodSeconds()) * PeriodSeconds());
         CreateOrMoveVLine(snap);
         MoveHLine(price);
      }
      return;
   }

   // keyboard controls (only master acts as controller)
   if(Input_ChartMode == MODE_MASTER && id == CHARTEVENT_KEYDOWN)
   {
      int key = (int)lparam;
      // R = start/restart
      if(key == 'R' || key == 'r')
      {
         // recompute base TF discovery in case new charts joined
         int found_secs = FindSmallestTFSeconds();
         if(found_secs <= 0) found_secs = PeriodSeconds();
         play_base_seconds = found_secs;
         play_base_period_enum = SecondsToPeriodEnum(found_secs);
         if(play_base_period_enum == 0) { play_base_period_enum = PERIOD_M1; play_base_seconds = 60; }

         // set start & end based on inputs
         play_start_time = ReplayStart;
         if(play_start_time == 0) play_start_time = iTime(_Symbol, play_base_period_enum, 1);
         if(ReplayEnd == 0) play_end_time = GetLastAvailableBaseTime(play_base_period_enum);
         else play_end_time = ReplayEnd;
         if(play_end_time < play_start_time) play_end_time = GetLastAvailableBaseTime(play_base_period_enum);

         long span = (long)(play_end_time - play_start_time);
         play_max_steps = (ulong)(span / play_base_seconds) + 1;
         play_current_step = 0;
         replay_running = true;
         GlobalVariableSet(GV_REPLAY_STATE, 1);
         Print("Replay STARTED. Base TF sec=", play_base_seconds, " steps=", (int)play_max_steps, " speed_ms=", speed_ms);
         // ensure timer interval
         EventSetMillisecondTimer(MathMax(50, speed_ms));
         return;
      }

      // P = pause/resume
      if(key == 'P' || key == 'p')
      {
         replay_running = !replay_running;
         GlobalVariableSet(GV_REPLAY_STATE, replay_running ? 1 : 0);
         if(replay_running) EventSetMillisecondTimer(MathMax(50, speed_ms));
         else EventKillTimer();
         Print("Replay ", replay_running ? "RESUMED" : "PAUSED");
         return;
      }

      // Right arrow = step forward one base candle
      if(key == 39) // VK_RIGHT
      {
         if(play_current_step < play_max_steps) play_current_step++;
         datetime tstep = StepToTime(play_start_time, play_current_step, play_base_seconds);
         BroadcastReplayTime(tstep, play_current_step);
         Print("Step forward -> ", TimeToString(tstep));
         return;
      }

      // Left arrow = step backward one base candle
      if(key == 37) // VK_LEFT
      {
         if(play_current_step > 0) play_current_step--;
         datetime tstep = StepToTime(play_start_time, play_current_step, play_base_seconds);
         BroadcastReplayTime(tstep, play_current_step);
         Print("Step backward -> ", TimeToString(tstep));
         return;
      }

      // + speed up (decrease ms)
      if(key == 43 || key == VK_OEM_PLUS) // plus key (might vary)
      {
         speed_ms = MathMax(50, speed_ms - 100);
         if(replay_running) EventSetMillisecondTimer(MathMax(50, speed_ms));
         Print("Speed up, ms=", speed_ms);
         return;
      }

      // - slow down (increase ms)
      if(key == 45 || key == VK_OEM_MINUS)
      {
         speed_ms = speed_ms + 100;
         if(replay_running) EventSetMillisecondTimer(MathMax(50, speed_ms));
         Print("Slow down, ms=", speed_ms);
         return;
      }
   }
}
//+------------------------------------------------------------------+
