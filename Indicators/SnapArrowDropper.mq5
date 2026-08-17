//+------------------------------------------------------------------+
//|                                         SnapArrowDropper.mq5     |
//| Press B to drop a Buy arrow, S to drop a Sell arrow              |
//| Arrows are interactable objects (you can move/delete them)       |
//+------------------------------------------------------------------+
#property copyright "Your Name"
#property version   "1.00"
#property indicator_chart_window

datetime g_cursor_time = 0;
double   g_cursor_price = 0;

//+------------------------------------------------------------------+
//| Initialization                                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   Print("Initialized. Press B for Buy arrow, S for Sell arrow.");
   ChartSetInteger(0, CHART_EVENT_KEYDOWN, true);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Chart Event Handler                                              |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   // Track mouse position
   if(id == CHARTEVENT_MOUSE_MOVE)
   {
      int sub;
      ChartXYToTimePrice(0,(int)lparam,(int)dparam,sub,g_cursor_time,g_cursor_price);
   }

   // Key pressed
   if(id == CHARTEVENT_KEYDOWN)
   {
      if(g_cursor_time==0) return; // no cursor position yet

      // --- BUY ARROW ---
      if(lparam=='B' || lparam=='b')
      {
         CreateArrow(true);
         return;
      }

      // --- SELL ARROW ---
      if(lparam=='S' || lparam=='s')
      {
         CreateArrow(false);
         return;
      }
   }
}

//+------------------------------------------------------------------+
//| Helper: Create Arrow                                             |
//+------------------------------------------------------------------+
void CreateArrow(bool isBuy)
{
   string name = (isBuy ? "BuyArrow_" : "SellArrow_") + (string)TimeLocal() + "_" + (string)MathRand();
   int arrowType = isBuy ? 233 : 234;  // Wingdings up/down arrow codes

   double snap_price = NearestOHLCPrice(g_cursor_time, g_cursor_price);

   if(!ObjectCreate(0, name, OBJ_ARROW, 0, g_cursor_time, snap_price))
   {
      Print("Failed to create arrow. Error: ", GetLastError());
      return;
   }

   ObjectSetInteger(0, name, OBJPROP_COLOR, isBuy ? clrLime : clrRed);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, name, OBJPROP_ARROWCODE, arrowType);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, true);

   ChartRedraw();
   Print(isBuy ? "Buy arrow added." : "Sell arrow added.");
}

//+------------------------------------------------------------------+
//| Helper: Snap to nearest candle OHLC                              |
//+------------------------------------------------------------------+
double NearestOHLCPrice(datetime time_at_cursor,double cursor_price)
{
   int bar=iBarShift(_Symbol,_Period,time_at_cursor);
   if(bar<0) return(cursor_price);

   double op=iOpen(_Symbol,_Period,bar);
   double hi=iHigh(_Symbol,_Period,bar);
   double lo=iLow(_Symbol,_Period,bar);
   double cl=iClose(_Symbol,_Period,bar);

   double snap=op;
   double min_diff=MathAbs(cursor_price-op);

   double diff=MathAbs(cursor_price-cl); if(diff<min_diff){min_diff=diff;snap=cl;}
   diff=MathAbs(cursor_price-hi); if(diff<min_diff){min_diff=diff;snap=hi;}
   diff=MathAbs(cursor_price-lo); if(diff<min_diff){min_diff=diff;snap=lo;}

   return(snap);
}
//+------------------------------------------------------------------+
