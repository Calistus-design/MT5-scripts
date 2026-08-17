//+------------------------------------------------------------------+
//|                                     WL_Sequence_Generator.mq5    |
//|    Generates a Win/Loss sequence based on a simple crossover     |
//|               for money management pressure testing.             |
//+------------------------------------------------------------------+
#property strict
#property version   "1.0"
#property description "SMA Crossover W/L Sequence Generator for MT5 Strategy Tester"

// --- Strategy Inputs ---
input int FastMAPeriod = 3;       // Fast Moving Average Period
input int SlowMAPeriod = 7;       // Slow Moving Average Period
input int ExpiryBars   = 3;       // Number of bars to hold the trade

// --- Internal Variables ---
int h_fast_sma;                   // Handle for the fast SMA
int h_slow_sma;                   // Handle for the slow SMA
int file_handle;                  // Handle for our output CSV file

// --- Trade State Variables ---
bool      trade_is_open    = false;
int       trade_entry_bar  = 0;
double    trade_entry_price= 0.0;
bool      trade_is_buy     = false;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   // 1. Get indicator handles
   h_fast_sma = iMA(_Symbol, _Period, FastMAPeriod, 0, MODE_SMA, PRICE_CLOSE);
   h_slow_sma = iMA(_Symbol, _Period, SlowMAPeriod, 0, MODE_SMA, PRICE_CLOSE);
   
   if(h_fast_sma == INVALID_HANDLE || h_slow_sma == INVALID_HANDLE)
   {
      Print("Error creating indicator handles. EA cannot start.");
      return(INIT_FAILED);
   }

   // 2. Create a unique filename and open the file for writing
   string filename = "WL_Sequence_" + _Symbol + "_" + EnumToString(_Period) + 
                     "_" + IntegerToString(FastMAPeriod) + 
                     "_" + IntegerToString(SlowMAPeriod) + 
                     "_" + IntegerToString(ExpiryBars) + ".csv";
                     
   file_handle = FileOpen(filename, FILE_WRITE|FILE_CSV, ",");
   
   if(file_handle == INVALID_HANDLE)
   {
      Print("Error opening the file for writing. EA cannot start.");
      return(INIT_FAILED);
   }
   
   Print("W/L Sequence Generator Initialized. Outputting to file: ", filename);
   
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   // Clean up: Release indicators and close the file
   IndicatorRelease(h_fast_sma);
   IndicatorRelease(h_slow_sma);
   FileClose(file_handle);
   Print("Generator finished. File closed.");
}

//+------------------------------------------------------------------+
//| Expert tick function (runs on every tick in the tester)          |
//+------------------------------------------------------------------+
void OnTick()
{
   // --- New Bar Detection ---
   static datetime last_bar_time = 0;
   datetime current_bar_time = (datetime)SeriesInfoInteger(_Symbol, _Period, SERIES_LASTBAR_DATE);
   
   if(current_bar_time == last_bar_time)
      return; // Not a new bar, do nothing
      
   last_bar_time = current_bar_time;

   // --- Get Data ---
   // We need SMA values for the last 2 completed bars (index 1 and 2)
   double fast_sma[2];
   double slow_sma[2];
   
   if(CopyBuffer(h_fast_sma, 0, 1, 2, fast_sma) < 2 || CopyBuffer(h_slow_sma, 0, 1, 2, slow_sma) < 2)
   {
      Print("Could not copy indicator buffers. Skipping tick.");
      return;
   }
   
   // For clarity: fast_sma[0] is bar 2, fast_sma[1] is bar 1 (most recent completed)
   double fast_prev = fast_sma[0];
   double fast_curr = fast_sma[1];
   double slow_prev = slow_sma[0];
   double slow_curr = slow_sma[1];
   
   int current_bar_index = (int)Bars(_Symbol, _Period) - 1;

   // --- LOGIC: MANAGE OPEN TRADE (EXIT) ---
   if(trade_is_open)
   {
      // Check if expiry time has been reached
      if(current_bar_index == trade_entry_bar + ExpiryBars)
      {
         // Exit at the close of the PREVIOUS bar
         double exit_price = iClose(_Symbol, _Period, 1);
         string result = "";
         
         // Determine Win or Loss
         if(trade_is_buy)
         {
            result = (exit_price > trade_entry_price) ? "W" : "L";
         }
         else // It's a sell
         {
            result = (exit_price < trade_entry_price) ? "L" : "W";
         }
         
         // Write the result to the file
         FileWrite(file_handle, result);
         
         // Reset trade state
         trade_is_open = false;
      }
      return; // Cannot enter a new trade on the same bar we exit
   }
   
   // --- LOGIC: LOOK FOR NEW TRADE (ENTRY) ---
   if(!trade_is_open)
   {
      bool buy_signal = false;
      bool sell_signal = false;
      
      // Check for Bullish Crossover (3 crosses ABOVE 7)
      if(fast_prev <= slow_prev && fast_curr > slow_curr)
      {
         buy_signal = true;
      }
      // Check for Bearish Crossover (3 crosses BELOW 7)
      else if(fast_prev >= slow_prev && fast_curr < slow_curr)
      {
         sell_signal = true;
      }
      
      // Execute the entry if a signal was found
      if(buy_signal || sell_signal)
      {
         trade_is_open     = true;
         trade_entry_bar   = current_bar_index;
         trade_entry_price = iOpen(_Symbol, _Period, 0); // Entry on the OPEN of the current bar
         trade_is_buy      = buy_signal;
      }
   }
}