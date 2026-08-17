//+------------------------------------------------------------------+
//|                                      ImportChartObjects.mq5      |
//|                 Restores trendlines, horizontals, and arrows     |
//+------------------------------------------------------------------+
#property copyright "Copyright 2025, CMM"
#property version   "1.01"
#property strict
#property description "Reads a text file and restores trendlines, horizontal lines, and arrows."

//+------------------------------------------------------------------+
//| Entry point                                                      |
//+------------------------------------------------------------------+
void OnStart()
  {
   //--- build filename from symbol and timeframe
   string symbol = _Symbol;
   string timeframe_str = PeriodToString(_Period);
   string file_name = symbol + "_" + timeframe_str + "_ChartObjects.txt";

   //--- try opening file
   int file_handle = FileOpen(file_name, FILE_READ | FILE_TXT);
   if(file_handle == INVALID_HANDLE)
     {
      MessageBox("The file '" + file_name + "' was not found in MQL5\\Files folder.", "File Not Found");
      return;
     }

   int lines_read = 0;
   int objects_created = 0;

   //--- read until file ends
   while(!FileIsEnding(file_handle))
     {
      string line = FileReadString(file_handle);
      if(StringLen(line) < 5) continue; // skip empty lines
      lines_read++;

      //--- split by commas
      string parts[];
      int count = StringSplit(line, ',', parts);

      if(count < 2) continue; // malformed line
      string obj_type = parts[0];

      //--- restore horizontal line
      if(obj_type == "HLINE" && count >= 6)
        {
         string name = parts[1];
         double price = StringToDouble(parts[2]);
         color col = (color)StringToInteger(parts[3]);
         int width = (int)StringToInteger(parts[4]);
         int style = (int)StringToInteger(parts[5]);

         if(ObjectFind(0, name) == -1)
           {
            if(ObjectCreate(0, name, OBJ_HLINE, 0, 0, price))
              {
               ObjectSetInteger(0, name, OBJPROP_COLOR, col);
               ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
               ObjectSetInteger(0, name, OBJPROP_STYLE, style);
               objects_created++;
              }
           }
        }

      //--- restore trendline
      else if(obj_type == "TREND" && count >= 10)
        {
         string name = parts[1];
         datetime t1 = StringToTime(parts[2]);
         double p1 = StringToDouble(parts[3]);
         datetime t2 = StringToTime(parts[4]);
         double p2 = StringToDouble(parts[5]);
         color col = (color)StringToInteger(parts[6]);
         int width = (int)StringToInteger(parts[7]);
         int style = (int)StringToInteger(parts[8]);
         bool ray = (bool)StringToInteger(parts[9]);

         if(ObjectFind(0, name) == -1)
           {
            if(ObjectCreate(0, name, OBJ_TREND, 0, t1, p1, t2, p2))
              {
               ObjectSetInteger(0, name, OBJPROP_COLOR, col);
               ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
               ObjectSetInteger(0, name, OBJPROP_STYLE, style);
               ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, ray);
               objects_created++;
              }
           }
        }

      //--- restore arrows
      else if(obj_type == "ARROW" && count >= 6)
        {
         string name = parts[1];
         datetime t = StringToTime(parts[2]);
         double p = StringToDouble(parts[3]);
         color col = (color)StringToInteger(parts[4]);
         int arrow_code = (int)StringToInteger(parts[5]);

         if(ObjectFind(0, name) == -1)
           {
            if(ObjectCreate(0, name, OBJ_ARROW, 0, t, p))
              {
               ObjectSetInteger(0, name, OBJPROP_COLOR, col);
               ObjectSetInteger(0, name, OBJPROP_ARROWCODE, arrow_code);
               objects_created++;
              }
           }
        }
     }

   FileClose(file_handle);

   ChartRedraw();

   string msg = StringFormat("Import Complete.\n\nLines read: %d\nObjects created: %d\nFile: %s",
                             lines_read, objects_created, file_name);
   MessageBox(msg, "Import Successful");
  }

//+------------------------------------------------------------------+
//| Convert timeframe enum to string                                 |
//+------------------------------------------------------------------+
string PeriodToString(ENUM_TIMEFRAMES period)
  {
   switch(period)
     {
      case PERIOD_M1:  return "M1";
      case PERIOD_M2:  return "M2";
      case PERIOD_M3:  return "M3";
      case PERIOD_M4:  return "M4";
      case PERIOD_M5:  return "M5";
      case PERIOD_M6:  return "M6";
      case PERIOD_M10: return "M10";
      case PERIOD_M12: return "M12";
      case PERIOD_M15: return "M15";
      case PERIOD_M20: return "M20";
      case PERIOD_M30: return "M30";
      case PERIOD_H1:  return "H1";
      case PERIOD_H2:  return "H2";
      case PERIOD_H3:  return "H3";
      case PERIOD_H4:  return "H4";
      case PERIOD_H6:  return "H6";
      case PERIOD_H8:  return "H8";
      case PERIOD_H12: return "H12";
      case PERIOD_D1:  return "D1";
      case PERIOD_W1:  return "W1";
      case PERIOD_MN1: return "MN1";
      default:         return EnumToString(period);
     }
  }
//+------------------------------------------------------------------+
