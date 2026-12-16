#property script_show_inputs
#property version "1.00"
// LBProbe: read-only broker/account spec probe (no trading). Writes LB\demo\broker_probe.txt
input int SampleSeconds = 100;
string out="";
void L(string s) { out+=s+"\r\n"; }
string D(double v,int d=8) { return DoubleToString(v,d); }
void OnStart()
  {
   for(int w=0;w<60 && !(TerminalInfoInteger(TERMINAL_CONNECTED) && AccountInfoDouble(ACCOUNT_BALANCE)>0 && TimeCurrent()>86400);w++) Sleep(500);   // wait for account sync
   L("# LBProbe "+TimeToString(TimeGMT(),TIME_DATE|TIME_SECONDS)+" UTC");
   L("demo="+(AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO?"true":"false")+" company="+AccountInfoString(ACCOUNT_COMPANY));
   long tm=AccountInfoInteger(ACCOUNT_TRADE_MODE), mm=AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   L("trade_mode="+IntegerToString(tm)+" ("+(tm==ACCOUNT_TRADE_MODE_DEMO?"DEMO":tm==ACCOUNT_TRADE_MODE_CONTEST?"CONTEST":"REAL")+")");
   L("margin_mode="+IntegerToString(mm)+" ("+(mm==ACCOUNT_MARGIN_MODE_RETAIL_HEDGING?"HEDGING":mm==ACCOUNT_MARGIN_MODE_RETAIL_NETTING?"NETTING":"EXCHANGE")+")");
   L("currency="+AccountInfoString(ACCOUNT_CURRENCY)+" balance="+D(AccountInfoDouble(ACCOUNT_BALANCE),2)+" equity="+D(AccountInfoDouble(ACCOUNT_EQUITY),2)+" leverage="+IntegerToString(AccountInfoInteger(ACCOUNT_LEVERAGE)));
   L("trade_allowed="+IntegerToString(AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))+" trade_expert="+IntegerToString(AccountInfoInteger(ACCOUNT_TRADE_EXPERT))+" limit_orders="+IntegerToString(AccountInfoInteger(ACCOUNT_LIMIT_ORDERS))+" stopout_mode="+IntegerToString(AccountInfoInteger(ACCOUNT_MARGIN_SO_MODE))+" so_call="+D(AccountInfoDouble(ACCOUNT_MARGIN_SO_CALL),1)+" so_so="+D(AccountInfoDouble(ACCOUNT_MARGIN_SO_SO),1));
   L("positions="+IntegerToString(PositionsTotal())+" orders="+IntegerToString(OrdersTotal()));
   datetime tc=TimeCurrent(), ts=TimeTradeServer(), tg=TimeGMT();
   L("TimeCurrent="+TimeToString(tc,TIME_DATE|TIME_SECONDS)+" TimeTradeServer="+TimeToString(ts,TIME_DATE|TIME_SECONDS)+" TimeGMT="+TimeToString(tg,TIME_DATE|TIME_SECONDS)+" TimeLocal="+TimeToString(TimeLocal(),TIME_DATE|TIME_SECONDS));
   L("offset_TradeServer_minus_GMT_h="+D((double)(ts-tg)/3600.0,3)+" offset_TimeCurrent_minus_GMT_h(last tick)="+D((double)(tc-tg)/3600.0,3));
   L("terminal_connected="+IntegerToString(TerminalInfoInteger(TERMINAL_CONNECTED))+" build="+IntegerToString(TerminalInfoInteger(TERMINAL_BUILD))+" ping_us="+IntegerToString(TerminalInfoInteger(TERMINAL_PING_LAST)));
   int n=SymbolsTotal(false); L("symbols_total="+IntegerToString(n));
   string cand=""; string up[2]={"USDJPY","XAUUSD"}; string found[2]={"",""};
   for(int i=0;i<n;i++)
     { string s=SymbolName(i,false); string u=s; StringToUpper(u);
       if(StringFind(u,"USDJPY")>=0 || StringFind(u,"XAUUSD")>=0 || StringFind(u,"GOLD")>=0) cand+=s+"["+SymbolInfoString(s,SYMBOL_PATH)+"] ";
       if(u==up[0]) found[0]=s; if(u==up[1]) found[1]=s; }
   L("candidates: "+cand);
   for(int k=0;k<2;k++)
     {
      string s=found[k]; L("--- "+up[k]+" exact name: '"+s+"'");
      if(s=="") continue;
      SymbolSelect(s,true); Sleep(1500);
      L("description="+SymbolInfoString(s,SYMBOL_DESCRIPTION)+" path="+SymbolInfoString(s,SYMBOL_PATH));
      L("digits="+IntegerToString(SymbolInfoInteger(s,SYMBOL_DIGITS))+" point="+D(SymbolInfoDouble(s,SYMBOL_POINT))+" contract_size="+D(SymbolInfoDouble(s,SYMBOL_TRADE_CONTRACT_SIZE),2)+" tick_size="+D(SymbolInfoDouble(s,SYMBOL_TRADE_TICK_SIZE))+" tick_value="+D(SymbolInfoDouble(s,SYMBOL_TRADE_TICK_VALUE))+" tick_value_profit="+D(SymbolInfoDouble(s,SYMBOL_TRADE_TICK_VALUE_PROFIT))+" tick_value_loss="+D(SymbolInfoDouble(s,SYMBOL_TRADE_TICK_VALUE_LOSS)));
      L("vol_min="+D(SymbolInfoDouble(s,SYMBOL_VOLUME_MIN),4)+" vol_step="+D(SymbolInfoDouble(s,SYMBOL_VOLUME_STEP),4)+" vol_max="+D(SymbolInfoDouble(s,SYMBOL_VOLUME_MAX),2)+" vol_limit="+D(SymbolInfoDouble(s,SYMBOL_VOLUME_LIMIT),2));
      L("stops_level_pts="+IntegerToString(SymbolInfoInteger(s,SYMBOL_TRADE_STOPS_LEVEL))+" freeze_level_pts="+IntegerToString(SymbolInfoInteger(s,SYMBOL_TRADE_FREEZE_LEVEL))+" trade_mode="+IntegerToString(SymbolInfoInteger(s,SYMBOL_TRADE_MODE))+" exemode="+IntegerToString(SymbolInfoInteger(s,SYMBOL_TRADE_EXEMODE))+" filling_flags="+IntegerToString(SymbolInfoInteger(s,SYMBOL_FILLING_MODE))+" order_mode="+IntegerToString(SymbolInfoInteger(s,SYMBOL_ORDER_MODE))+" calc_mode="+IntegerToString(SymbolInfoInteger(s,SYMBOL_TRADE_CALC_MODE)));
      L("swap_mode="+IntegerToString(SymbolInfoInteger(s,SYMBOL_SWAP_MODE))+" swap_long="+D(SymbolInfoDouble(s,SYMBOL_SWAP_LONG),4)+" swap_short="+D(SymbolInfoDouble(s,SYMBOL_SWAP_SHORT),4)+" swap_3day="+IntegerToString(SymbolInfoInteger(s,SYMBOL_SWAP_ROLLOVER3DAYS)));
      L("ccy_base="+SymbolInfoString(s,SYMBOL_CURRENCY_BASE)+" ccy_profit="+SymbolInfoString(s,SYMBOL_CURRENCY_PROFIT)+" ccy_margin="+SymbolInfoString(s,SYMBOL_CURRENCY_MARGIN)+" margin_initial="+D(SymbolInfoDouble(s,SYMBOL_MARGIN_INITIAL),2)+" margin_hedged="+D(SymbolInfoDouble(s,SYMBOL_MARGIN_HEDGED),2));
      MqlTick t; SymbolInfoTick(s,t); L("tick bid="+D(t.bid,5)+" ask="+D(t.ask,5)+" time="+TimeToString(t.time,TIME_DATE|TIME_SECONDS)+" spread_pts_now="+IntegerToString(SymbolInfoInteger(s,SYMBOL_SPREAD))+" spread_float="+IntegerToString(SymbolInfoInteger(s,SYMBOL_SPREAD_FLOAT)));
      double mg=0; if(OrderCalcMargin(ORDER_TYPE_BUY,s,1.0,t.ask,mg)) L("margin_1lot_buy="+D(mg,2));
      double pf=0; if(OrderCalcProfit(ORDER_TYPE_BUY,s,1.0,t.ask,t.ask+SymbolInfoDouble(s,SYMBOL_TRADE_TICK_SIZE)*100,pf)) L("profit_1lot_for_100_ticks="+D(pf,4));
      double l1=0; double pxsl=(k==0?t.ask-0.5:t.ask-20.0); if(OrderCalcProfit(ORDER_TYPE_BUY,s,1.0,t.ask,pxsl,l1)) L("loss_1lot_for_sl_dist("+D(t.ask-pxsl,2)+")="+D(l1,4));
      for(int d=1;d<=5;d++) { datetime a,b; if(SymbolInfoSessionTrade(s,(ENUM_DAY_OF_WEEK)d,0,a,b)) L("session_trade dow"+IntegerToString(d)+"[0] "+TimeToString(a,TIME_MINUTES)+"-"+TimeToString(b,TIME_MINUTES)); }
      MqlRates r[]; int c=CopyRates(s,PERIOD_M15,0,200,r); L("M15 bars copied="+IntegerToString(c)+(c>0?" last_open="+TimeToString(r[c-1].time,TIME_DATE|TIME_MINUTES)+" first_open="+TimeToString(r[0].time,TIME_DATE|TIME_MINUTES):""));
      if(c>1) { int dg=(int)SymbolInfoInteger(s,SYMBOL_DIGITS); L("M15 bar0 time mod 900 = "+IntegerToString((long)r[c-1].time%900)); }
     }
   // spread sampling (ask-bid), every 500 ms
   int ns=SampleSeconds*2; 
   double arr0[], arr1[]; ArrayResize(arr0,ns); ArrayResize(arr1,ns); int c0=0,c1=0;
   for(int i=0;i<ns;i++)
     { MqlTick t;
       if(found[0]!="" && SymbolInfoTick(found[0],t) && t.ask>0) arr0[c0++]=t.ask-t.bid;
       if(found[1]!="" && SymbolInfoTick(found[1],t) && t.ask>0) arr1[c1++]=t.ask-t.bid;
       Sleep(500); }
   for(int k=0;k<2;k++)
     { int cnt=(k==0?c0:c1); if(cnt<5) continue; double a[]; ArrayResize(a,cnt); for(int i=0;i<cnt;i++) a[i]=(k==0?arr0[i]:arr1[i]);
       ArraySort(a); double sum=0; for(int i=0;i<cnt;i++) sum+=a[i];
       L("SPREAD "+up[k]+" samples="+IntegerToString(cnt)+" min="+D(a[0],5)+" median="+D(a[cnt/2],5)+" mean="+D(sum/cnt,5)+" p90="+D(a[(int)(cnt*0.9)],5)+" max="+D(a[cnt-1],5)); }
   int h=FileOpen("LB\\demo\\broker_probe.txt",FILE_WRITE|FILE_BIN);
   if(h!=INVALID_HANDLE) { uchar b[]; StringToCharArray(out,b,0,StringLen(out),CP_UTF8); FileWriteArray(h,b); FileClose(h); }
   Print("LBProbe done");
  }
