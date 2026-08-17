//+------------------------------------------------------------------+
//|                                         SnapTrendRayFollow.mq5   |
//| Interactive trendline ray with point toggle and locking          |
//| Q: update active point, A: switch active point, W: lock line     |
//| Esc: cancel preview, D: delete nearest trendline                |
//+------------------------------------------------------------------+
#property copyright "Your Name"
#property version   "1.02"
#property indicator_chart_window

// ----------------------------- Globals --------------------------------
enum ActivePoint { POINT_FIRST=0, POINT_SECOND=1 };
enum SnapState  { STATE_IDLE=0, STATE_FOLLOW_MOUSE=1 };

int      g_state = STATE_IDLE;
ActivePoint g_active_point = POINT_SECOND; // default second point active

datetime g_cursor_time = 0;
double   g_cursor_price = 0;

datetime g_first_time = 0;
double   g_first_price = 0.0;

string   g_preview_name = "";

//+------------------------------------------------------------------+
//| Initialization                                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   Print("SnapTrendRayFollow initialized. Q: update active point, A: switch point, W: lock. Esc: cancel. D: delete nearest trendline.");
   MathSrand((int)TimeLocal());
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Deinitialization                                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_state == STATE_FOLLOW_MOUSE && StringLen(g_preview_name) > 0)
      ObjectDelete(0, g_preview_name);
   Print("SnapTrendRayFollow deinitialized.");
}

//+------------------------------------------------------------------+
//| OnCalculate (not used)                                           |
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
   return(rates_total);
}

//+------------------------------------------------------------------+
//| Chart event handler                                               |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
{
   // Mouse moved
   if(id == CHARTEVENT_MOUSE_MOVE)
   {
      int sub_window = 0;
      if(!ChartXYToTimePrice(0, (int)lparam, (int)dparam, sub_window, g_cursor_time, g_cursor_price))
         return;

      // Update preview if active
      if(g_state == STATE_FOLLOW_MOUSE && StringLen(g_preview_name) > 0)
      {
         double snap_price = NearestOHLCPrice(g_cursor_time, g_cursor_price);
         UpdatePreviewEndpoint(g_preview_name, g_cursor_time, snap_price);
      }
      return;
   }

   // Key pressed
   if(id == CHARTEVENT_KEYDOWN)
   {
      // Q: update active point
      if(lparam=='Q' || lparam=='q')
      {
         if(g_cursor_time==0)
         {
            Print("Move mouse over chart first.");
            return;
         }

         // If idle, start new trendline
         if(g_state==STATE_IDLE)
         {
            g_first_time = g_cursor_time;
            g_first_price = NearestOHLCPrice(g_cursor_time, g_cursor_price);

            string name = "SnapTrendPreview_" + (string)TimeLocal() + "_" + (string)MathRand();
            g_preview_name = name;

            // Always default: second point active
            g_active_point = POINT_SECOND;

            if(!ObjectCreate(0,g_preview_name,OBJ_TREND,0,g_first_time,g_first_price,g_first_time,g_first_price))
            {
               Print("Failed to create preview. Error: ", GetLastError());
               g_preview_name="";
               return;
            }

            ObjectSetInteger(0,g_preview_name,OBJPROP_COLOR,clrAqua); // second point active color
            ObjectSetInteger(0,g_preview_name,OBJPROP_WIDTH,1);       // slim
            ObjectSetInteger(0,g_preview_name,OBJPROP_STYLE,STYLE_DOT); // broken
            ObjectSetInteger(0,g_preview_name,OBJPROP_RAY_RIGHT,true);
            ObjectSetInteger(0,g_preview_name,OBJPROP_SELECTABLE,true);
            ObjectSetInteger(0,g_preview_name,OBJPROP_SELECTED,true);

            g_state = STATE_FOLLOW_MOUSE;
            Print("First anchor set at ",DoubleToString(g_first_price,_Digits),". Second point active. Press Q to update it, A to toggle point.");
            ChartRedraw();
            return;
         }

         // Update active point position
         if(g_state==STATE_FOLLOW_MOUSE && StringLen(g_preview_name) > 0)
         {
            double snap_price = NearestOHLCPrice(g_cursor_time, g_cursor_price);

            if(g_active_point==POINT_FIRST)
            {
               ObjectMove(0,g_preview_name,0,g_cursor_time,snap_price);
               ObjectSetInteger(0,g_preview_name,OBJPROP_COLOR,clrYellow);
            }
            else
            {
               ObjectMove(0,g_preview_name,1,g_cursor_time,snap_price);
               ObjectSetInteger(0,g_preview_name,OBJPROP_COLOR,clrAqua);
            }
            ObjectSetInteger(0,g_preview_name,OBJPROP_SELECTED,true);
            ChartRedraw();
            return;
         }
      }

      // A: toggle active point
      if(lparam=='A' || lparam=='a')
      {
         if(g_state==STATE_FOLLOW_MOUSE && StringLen(g_preview_name)>0)
         {
            if(g_active_point==POINT_FIRST)
               g_active_point = POINT_SECOND;
            else
               g_active_point = POINT_FIRST;

            // Change color based on active point
            if(g_active_point==POINT_FIRST)
               ObjectSetInteger(0,g_preview_name,OBJPROP_COLOR,clrYellow);
            else
               ObjectSetInteger(0,g_preview_name,OBJPROP_COLOR,clrAqua);

            ChartRedraw();
         }
         return;
      }

      // W: lock trendline
      if(lparam=='W' || lparam=='w')
      {
         if(g_state==STATE_FOLLOW_MOUSE && StringLen(g_preview_name)>0)
         {
            FinalizePreview(g_preview_name);
            g_preview_name="";
            g_state=STATE_IDLE;
            g_active_point=POINT_SECOND; // reset default for next trendline
            ChartRedraw();
         }
         return;
      }

      // Esc: cancel preview
      if(lparam==27 && g_state==STATE_FOLLOW_MOUSE)
      {
         if(StringLen(g_preview_name)>0)
            ObjectDelete(0,g_preview_name);
         g_preview_name="";
         g_state=STATE_IDLE;
         g_active_point=POINT_SECOND; // reset default
         Print("Preview cancelled.");
         ChartRedraw();
         return;
      }

      // D: delete nearest trendline
      if(lparam=='D' || lparam=='d')
      {
         DeleteNearestTrendline();
         ChartRedraw();
         return;
      }
   }
}

//+------------------------------------------------------------------+
//| Nearest OHLC price for cursor                                     |
//+------------------------------------------------------------------+
double NearestOHLCPrice(datetime time_at_cursor,double cursor_price)
{
   int bar=iBarShift(_Symbol,_Period,time_at_cursor);
   if(bar<0) return(SymbolInfoDouble(_Symbol,SYMBOL_BID));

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
//| Update endpoint of preview trendline                               |
//+------------------------------------------------------------------+
bool UpdatePreviewEndpoint(const string name, datetime new_time, double new_price)
{
   if(ObjectFind(0,name)<0) return(false);

   if(g_active_point==POINT_FIRST)
      ObjectMove(0,name,0,new_time,new_price);
   else
      ObjectMove(0,name,1,new_time,new_price);

   ObjectSetInteger(0,name,OBJPROP_SELECTED,true);
   ChartRedraw();
   return(true);
}

//+------------------------------------------------------------------+
//| Finalize preview trendline                                        |
//+------------------------------------------------------------------+
void FinalizePreview(const string name)
{
   double price1=ObjectGetDouble(0,name,OBJPROP_PRICE,0);
   double price2=ObjectGetDouble(0,name,OBJPROP_PRICE,1);
   datetime time1=(datetime)ObjectGetInteger(0,name,OBJPROP_TIME,0);
   datetime time2=(datetime)ObjectGetInteger(0,name,OBJPROP_TIME,1);

   string perm_name="TrendRay_" + (string)TimeLocal() + "_" + (string)MathRand();

   if(!ObjectCreate(0,perm_name,OBJ_TREND,0,time1,price1,time2,price2))
   {
      Print("Failed to create permanent ray. Error: ",GetLastError());
      return;
   }

   ObjectSetInteger(0,perm_name,OBJPROP_COLOR,clrDodgerBlue);
   ObjectSetInteger(0,perm_name,OBJPROP_WIDTH,1); // slim
   ObjectSetInteger(0,perm_name,OBJPROP_STYLE,STYLE_SOLID);
   ObjectSetInteger(0,perm_name,OBJPROP_RAY_RIGHT,true);
   ObjectSetInteger(0,perm_name,OBJPROP_SELECTABLE,true);

   if(!ObjectDelete(0,name))
      Print("Warning: could not delete preview object ",name);

   Print("Trendline ray locked from ",DoubleToString(price1,_Digits)," to ",DoubleToString(price2,_Digits));
}

//+------------------------------------------------------------------+
//| Delete nearest trendline                                          |
//+------------------------------------------------------------------+
void DeleteNearestTrendline()
{
   if(g_cursor_time==0){Print("Move mouse over chart first."); return;}

   string closest="";
   double closest_dist=DBL_MAX;
   int total=ObjectsTotal(0);
   for(int i=0;i<total;i++)
   {
      string name=ObjectName(0,i);
      if(ObjectGetInteger(0,name,OBJPROP_TYPE)==OBJ_TREND)
      {
         double p1=ObjectGetDouble(0,name,OBJPROP_PRICE,0);
         double p2=ObjectGetDouble(0,name,OBJPROP_PRICE,1);

         double dist=MathMin(MathAbs(p1-g_cursor_price),MathAbs(p2-g_cursor_price));
         if(dist<closest_dist){closest_dist=dist; closest=name;}
      }
   }

   if(StringLen(closest)>0)
   {
      if(ObjectDelete(0,closest))
         Print("Deleted trendline: ",closest);
      else
         Print("Failed to delete trendline: ",closest," | Error: ",GetLastError());
   }
   else Print("No trendlines found to delete.");
}
//+------------------------------------------------------------------+
