//+------------------------------------------------------------------+
//| TokyoLondonHandover.mq5 - DEMO forward test of the two kept         |
//| London-open breakouts.    |
//| Rules = code/robust.py lb2 base / code/strategies.py london_breakout|
//|  Range  : high/low of M15 bars 00:00-06:45 Europe/London (bid)      |
//|  Entry  : stop entry when bid crosses range high (long) / low       |
//|           (short), only 07:00-11:59 London, max 1 trade per London  |
//|           day per symbol                                            |
//|  Stop   : opposite side of the range (k=1.0)                        |
//|  Target : USDJPY none; XAUUSD 1R from the actual fill               |
//|  Exit   : flat at 17:00 London                                      |
//|  USDJPY : no entries 10:00-10:59 Europe/Amsterdam, none on Tuesday  |
//|  News   : no entries in windows from news_blocks_ea.csv (calendar   |
//|           15 min before .. 60 min after, rounded to M15 bars, plus  |
//|           optional supervisor news_block.json hook)       |
//|  Size   : 1% of equity at the stop distance, leverage cap FX 30x,   |
//|           gold 20x; if even the min lot risks > MaxMinLotRiskPct,   |
//|           the trade is tracked as a SHADOW (virtual) trade instead  |
//|  Time guard (1.05): no range building and no entries until the    |
//|           terminal is connected, TimeCurrent is within 120 s of    |
//|           TimeTradeServer and the server offset is a whole/half    |
//|           hour in -12..+14 h; guardian exits always stay active   |
//|  Gap guard (1.06): an outage = EA not running (host/terminal frozen,|
//|           Tick() not called for > 30 s), terminal disconnected,    |
//|           TimeCurrent stalled (> 120 s) or the symbol quote stale  |
//|           (> 300 s). After every outage, and when arming late, the |
//|           gap is re-checked on M1 bars: an unblocked breakout in an |
//|           EARLIER M15 bar is not chased (the backtest entered then);|
//|           one in the CURRENT M15 bar may still be entered, same    |
//|           side only. Every skipped entry is logged with its reason |
//|           (entry_events.csv); "no breakout" is written only when   |
//|           the M1 bars of 07:00-12:00 London really show none.      |
//+------------------------------------------------------------------+
#property strict
#property version "1.06"
#include <Trade\Trade.mqh>

input double RiskPct          = 1.0;
input double MaxMinLotRiskPct = 1.5;
input long   MagicBase        = 26120900;
input int    TesterOffsetMode = 1;    // tester only: 0 fixed TesterGMTOffset, 1 GMT+2/+3 by US DST, 2 by EU DST
input int    TesterGMTOffset  = 2;
input bool   UseNewsFile      = true;
input string FilesDir         = "LB\\demo";             // per-account folder under MQL5/Files
input string NewsFile         = "LB\\news_blocks_ea.csv"; // shared news windows written by live/sync.py
input int    MinLotPolicy     = 1;    // 1: lots = max(1%-risk lots, min lot) (real order, actual % risk logged); 0: shadow trade if min lot risks > MaxMinLotRiskPct
input string AccountLabel     = "demo";   // free-text label; never put an account number here
// ---- risk guardian ----
input double GapATRMult       = 1.0;  // gap threshold = GapATRMult x ATR(14,M15) (tick-to-tick or M15 bar-open jump)
input double SLGapATRMult     = 0.1;  // "through SL": price beyond SL by > max(spread, SLGapATRMult x ATR) while still open
input double DailyLossPct     = 3.0;  // halt when (day-start equity - equity)/day-start equity >= this (Amsterdam day)
// ---- tester-only test hooks (ignored live) ----
input datetime TestEntryUTC   = 0;    // force one entry at this UTC time
input int    TestSymbol       = 0;    // 0 USDJPY, 1 XAUUSD
input int    TestSide         = 1;
input double TestSLATR        = 20;   // SL distance of the forced entry in ATR(14,M15)
input bool   TestNoFlat       = false;// keep the forced position over the 17:00 London flat (weekend-gap test)
input bool   TestOnly         = false;// no strategy entries, only the forced one
input int    TestGuardFault   = 0;    // tester only: simulate a time-guard failure: 0 none, 1 disconnected, 2 stale tick (TimeCurrent 1 h behind),
                                      //   3 pre-sync (server time = GMT -> offset 0, stale tick), 4 offset +2:17 (not whole/half hour), 5 offset +15 h,
                                      //   6 EA frozen (no Tick() at all in the window = host suspend / hung terminal)
input datetime TestGuardFaultFromUTC = 0; // tester only: fault window start (UTC)
input datetime TestGuardFaultToUTC   = 0; // tester only: fault window end (UTC)
input bool   TestGuardBypass  = false;// tester only: disable the time guard (reproduces the 1.04 behaviour)
input bool   TestUseNewsFile  = false;// tester only: load news blocks from Common\Files\LBnews\news_blocks_ea.csv (replays the live news filter)

string SYM[2]  = {"USDJPY","XAUUSD"};
double TPR[2]  = {0.0, 1.0};
double LEV[2]  = {30.0, 20.0};
bool   BADF[2] = {true, false};

struct SState
  {
   int      day;
   double   rh, rl;
   int      status;      // 0 wait range, 1 armed, 2 real trade open, 3 done for day, 4 shadow open
   int      side;
   ulong    posid;
   double   intended, trig, fill, spread, sl, tp, lots, risk_usd;
   long     sig_utc;
   int      tday;         // London day of the open trade
   string   note;
   double   pct_risk;
   int      nflag;        // 1 = entry window was news-blocked earlier that day
   string   exitwhy;      // guardian reason for an EA-initiated close
  };
SState S[2];
CTrade trade;
string DIR = "LB\\demo";
string GVN = "";
// guardian state
double lastBid[2] = {0,0}; datetime lastBar[2] = {0,0}; int atrH[2] = {INVALID_HANDLE,INVALID_HANDLE}; double thrNow[2] = {0,0};
double dayStartEq = 0; int dayStartDate = 0; bool halted = false; string HGV = ""; bool testDone = false;
int    FF  = 0;
long   bS[], bE[]; string bY[]; int nb = 0; long blocksLoaded = 0; bool newsOK = false;
long   lastHB = 0;
bool   timeOK = false; bool guardKnown = false; int armOff[2] = {INT_MIN,INT_MIN};   // time guard state (armOff: offset the range was built with)
// 1.06 gap guard state: gapFrom = UTC start of an outage still to be re-checked (0 none, -1 from 07:00 London)
#define FREEZE_SEC 30
long   lastRunUTC = 0; long gTcU = 0; string guardWhy = "";
long   gapFrom[2] = {0,0}; long gapScanT0[2] = {0,0}; long missBar[2] = {0,0}; int missSide[2] = {0,0};
string lastSkip[2] = {"",""}; long lastSkipT[2] = {0,0};

//---------------- time helpers ----------------
datetime NthSunday(int y,int m,int n)
  { MqlDateTime t; ZeroMemory(t); t.year=y; t.mon=m; t.day=1; datetime d=StructToTime(t); MqlDateTime x; TimeToStruct(d,x);
    int add=(7-x.day_of_week)%7; return d+(add+7*(n-1))*86400; }
datetime LastSunday(int y,int m)
  { MqlDateTime t; ZeroMemory(t); t.year=(m==12?y+1:y); t.mon=(m==12?1:m+1); t.day=1; datetime d=StructToTime(t)-86400;
    MqlDateTime x; TimeToStruct(d,x); return d-x.day_of_week*86400; }
bool EUDST(datetime u) { MqlDateTime t; TimeToStruct(u,t); return u>=LastSunday(t.year,3)+3600 && u<LastSunday(t.year,10)+3600; }
bool USDST(datetime u) { MqlDateTime t; TimeToStruct(u,t); return u>=NthSunday(t.year,3,2)+7*3600 && u<NthSunday(t.year,11,1)+6*3600; }
bool IsTester() { return (bool)MQLInfoInteger(MQL_TESTER); }
int TesterOff(datetime srv)
  { if(TesterOffsetMode==1) return (USDST(srv-2*3600)?3:2)*3600; if(TesterOffsetMode==2) return (EUDST(srv-2*3600)?3:2)*3600; return TesterGMTOffset*3600; }
datetime NowUTC() { if(IsTester()) return TimeCurrent()-TesterOff(TimeCurrent()); return TimeGMT(); }
bool TFault() { if(!IsTester() || TestGuardFault<=0) return false; datetime u=TimeCurrent()-TesterOff(TimeCurrent()); return u>=TestGuardFaultFromUTC && u<TestGuardFaultToUTC; }
int TFaultOff() { return (TestGuardFault==3?0:(TestGuardFault==4?2*3600+17*60:15*3600)); }   // offset a faulty terminal would report
int SrvOff()
  { if(IsTester()) { if(TFault() && TestGuardFault>=3) return (int)(MathRound(TFaultOff()/1800.0)*1800); return TesterOff(TimeCurrent()); }
    long d=(long)(TimeTradeServer()-TimeGMT()); return (int)(MathRound(d/1800.0)*1800); }
// Time guard: true only when the terminal is connected, a fresh tick exists (TimeCurrent within 120 s of TimeTradeServer)
// and the measured server offset (TimeTradeServer - TimeGMT) is a whole or half hour within -12..+14 h.
bool TimeGuard(string &why)
  {
   bool conn; long tc, tts, gmt;
   if(IsTester())
     { conn=true; tc=(long)TimeCurrent(); tts=tc; gmt=tc-TesterOff(TimeCurrent());
       if(TFault())
         { if(TestGuardFault==1) conn=false;
           else if(TestGuardFault==2) tc=tts-3600;
           else if(TestGuardFault==3) { gmt=tts; tc=tts-3600; }
           else gmt=tts-TFaultOff(); } }
   else { conn=(bool)TerminalInfoInteger(TERMINAL_CONNECTED); tc=(long)TimeCurrent(); tts=(long)TimeTradeServer(); gmt=(long)TimeGMT(); }
   why=""; gTcU=tc-(tts-gmt);            // 1.06: last tick time in UTC (start of a stall)
   if(!conn) { why="terminal not connected"; return false; }
   if(MathAbs(tc-tts)>120) { why=StringFormat("no fresh tick: TimeCurrent %s vs TimeTradeServer %s (%I64d s)",TimeToString((datetime)tc,TIME_DATE|TIME_SECONDS),TimeToString((datetime)tts,TIME_DATE|TIME_SECONDS),tc-tts); return false; }
   long raw=tts-gmt, r=(long)(MathRound(raw/1800.0)*1800);
   if(MathAbs(raw-r)>120) { why=StringFormat("server offset %.3f h is not a whole/half hour",raw/3600.0); return false; }
   if(r<-12*3600 || r>14*3600) { why=StringFormat("server offset %.1f h outside -12..+14 h",r/3600.0); return false; }
   return true;
  }
datetime LondonT(datetime u) { return u+(EUDST(u)?3600:0); }
datetime AmsT(datetime u)    { return u+(EUDST(u)?7200:3600); }
string   Iso(long u)         { if(u<=0) return ""; string s=TimeToString((datetime)u,TIME_DATE|TIME_SECONDS); StringReplace(s,".","-"); StringReplace(s," ","T"); return s+"Z"; }
datetime LondonMidUTC(datetime u) { datetime l=LondonT(u); datetime m=l-(l%86400); return m-(EUDST(u)?3600:0); }

//---------------- files ----------------
string P(string f) { return DIR+"\\"+f; }
string AmsStr(long u) { if(u<=0) return ""; string s=TimeToString(AmsT((datetime)u),TIME_DATE|TIME_SECONDS); StringReplace(s,".","-"); return s; }
bool AtomicWrite(string f,string txt)
  {
   string tmp=f+".tmp";
   int h=FileOpen(P(tmp),FILE_WRITE|FILE_BIN|FF); if(h==INVALID_HANDLE) { Print("write fail ",f," ",GetLastError()); return false; }
   uchar a[]; int n=StringToCharArray(txt,a,0,WHOLE_ARRAY,CP_UTF8); if(n>0) n--; FileWriteArray(h,a,0,n); FileClose(h);
   return FileMove(P(tmp),FF,P(f),FILE_REWRITE|FF);
  }
string ReadAll(string f)
  {
   if(!FileIsExist(P(f),FF)) return "";
   int h=FileOpen(P(f),FILE_READ|FILE_BIN|FF); if(h==INVALID_HANDLE) return "";
   uchar a[]; int sz=(int)FileSize(h); string s=""; if(sz>0) { FileReadArray(h,a,0,sz); s=CharArrayToString(a,0,sz,CP_UTF8); } FileClose(h); return s;
  }
string HDR="entry_time,exit_time,symbol,side,lots,entry,sl,tp,exit,pnl_usd,r,pct_risk,spread_at_entry,slippage,news_block_flag,note,mode,account,london_day,signal_time_utc,intended_price,position_id,exit_reason\n";
bool BlockOverlap(int k,long a,long b)
  { for(int i=0;i<nb;i++) if(bS[i]<b && bE[i]>a && (bY[i]=="ALL" || StringFind(bY[i],SYM[k])>=0)) return true; return false; }
void LogTrade(int k,string mode,long exit_utc,double exitp,string reason,double pnl)
  {
   string s=SYM[k]; int dg=(int)SymbolInfoInteger(s,SYMBOL_DIGITS);
   double slip=S[k].side*(S[k].fill-S[k].intended);
   double r=(S[k].risk_usd>0? pnl/S[k].risk_usd : 0);
   string nf=""; if(S[k].nflag&1) nf="entry_delayed"; if(BlockOverlap(k,S[k].sig_utc,exit_utc)) nf+=(nf==""?"":"+")+"news_during_trade";
   string aut=(reason=="tp"?"TP hit":(reason=="stop"?"stop":(reason=="flat_17h_london"?"17:00 London close":reason)));
   if(StringFind(reason,"gap exit")==0) reason="gap_exit"; else if(StringFind(reason,"halt")==0) reason="halt_close";
   string nt=aut+(StringLen(S[k].note)>0?"; "+S[k].note:""); StringReplace(nt,",",";");
   string row=StringFormat("%s,%s,%s,%s,%.2f,%s,%s,%s,%s,%.2f,%.3f,%.2f,%s,%s,%s,%s,%s,%s,%d,%s,%s,%I64u,%s\n",
      AmsStr(S[k].sig_utc),AmsStr(exit_utc),s,(S[k].side>0?"long":"short"),S[k].lots,DoubleToString(S[k].fill,dg),DoubleToString(S[k].sl,dg),
      (S[k].tp>0?DoubleToString(S[k].tp,dg):""),DoubleToString(exitp,dg),pnl,r,S[k].pct_risk,DoubleToString(S[k].spread,dg),DoubleToString(slip,dg),nf,nt,
      mode,AccountLabel,S[k].tday,Iso(S[k].sig_utc),DoubleToString(S[k].intended,dg),S[k].posid,reason);
   string cur=ReadAll("trades.csv"); if(cur=="") cur=HDR;
   AtomicWrite("trades.csv",cur+row);
   Print("TRADE ",row);
  }
void SaveState()
  {
   string kv="";
   for(int k=0;k<2;k++)
      kv+=StringFormat("%d|%d|%.10g|%.10g|%d|%d|%I64u|%.10g|%.10g|%.10g|%.10g|%.10g|%.10g|%.10g|%.10g|%I64d|%d|%s|%.4f|%d|%s|%.10g\n",k,S[k].day,S[k].rh,S[k].rl,S[k].status,S[k].side,S[k].posid,
         S[k].intended,S[k].trig,S[k].fill,S[k].spread,S[k].sl,S[k].tp,S[k].lots,S[k].risk_usd,S[k].sig_utc,S[k].tday,S[k].note,S[k].pct_risk,S[k].nflag,S[k].exitwhy,lastBid[k]);
   AtomicWrite("ea_state.txt",kv);
   WriteJSON();
  }
string ST(int st) { string a[5]={"waiting_for_range","armed","in_trade","done_for_day","shadow_trade_open"}; return a[st]; }
void WriteJSON()
  {
   datetime now=NowUTC();
   string j=StringFormat("{\n \"heartbeat_utc\": \"%s\",\n \"ea\": \"LondonBreakoutLive v1.06\",\n \"label\": \"%s\",\n \"min_lot_policy\": %d,\n \"demo\": %s,\n \"connected\": %s,\n \"algo_trading_allowed\": %s,\n \"equity\": %.2f,\n \"balance\": %.2f,\n \"server_gmt_offset_h\": %.1f,\n \"news_file_ok\": %s,\n \"news_blocks_loaded\": %d,\n \"time_guard_ok\": %s,\n \"halted\": %s,\n \"day_start_equity\": %.2f,\n \"day_loss_pct\": %.2f,\n \"daily_loss_limit_pct\": %.2f,\n \"gap_threshold\": \"%.2f x ATR(14,M15): USDJPY %.4f, XAUUSD %.3f\",\n \"symbols\": {",
      Iso(now),AccountLabel,MinLotPolicy,(AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO?"true":"false"),
      (TerminalInfoInteger(TERMINAL_CONNECTED)?"true":"false"),((TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)&&MQLInfoInteger(MQL_TRADE_ALLOWED))?"true":"false"),
      AccountInfoDouble(ACCOUNT_EQUITY),AccountInfoDouble(ACCOUNT_BALANCE),SrvOff()/3600.0,(newsOK?"true":"false"),nb,(timeOK?"true":"false"),(halted?"true":"false"),dayStartEq,DayLossPct(),DailyLossPct,GapATRMult,thrNow[0],thrNow[1]);
   for(int k=0;k<2;k++)
      j+=StringFormat("%s\n  \"%s\": {\"london_day\": %d, \"status\": \"%s\", \"range_high\": %.10g, \"range_low\": %.10g, \"side\": %d, \"position_id\": %I64u, \"lots\": %.2f, \"fill\": %.10g, \"sl\": %.10g, \"tp\": %.10g, \"pct_risk\": %.2f, \"note\": \"%s\"}",
         (k?",":""),SYM[k],S[k].day,ST(S[k].status),S[k].rh,S[k].rl,S[k].side,S[k].posid,S[k].lots,S[k].fill,S[k].sl,S[k].tp,S[k].pct_risk,S[k].note);
   j+="\n }\n}\n";
   AtomicWrite("state.json",j);
   lastHB=(long)now;
  }
void LoadState()
  {
   string t=ReadAll("ea_state.txt"); if(t=="") return;
   string lines[]; int n=StringSplit(t,'\n',lines);
   for(int i=0;i<n;i++)
     {
      string f[]; if(StringSplit(lines[i],'|',f)<18) continue; int k=(int)StringToInteger(f[0]); if(k<0||k>1) continue;
      S[k].day=(int)StringToInteger(f[1]); S[k].rh=StringToDouble(f[2]); S[k].rl=StringToDouble(f[3]); S[k].status=(int)StringToInteger(f[4]);
      S[k].side=(int)StringToInteger(f[5]); S[k].posid=(ulong)StringToInteger(f[6]); S[k].intended=StringToDouble(f[7]); S[k].trig=StringToDouble(f[8]);
      S[k].fill=StringToDouble(f[9]); S[k].spread=StringToDouble(f[10]); S[k].sl=StringToDouble(f[11]); S[k].tp=StringToDouble(f[12]);
      S[k].lots=StringToDouble(f[13]); S[k].risk_usd=StringToDouble(f[14]); S[k].sig_utc=StringToInteger(f[15]); S[k].tday=(int)StringToInteger(f[16]); S[k].note=f[17];
      if(ArraySize(f)>=20) { S[k].pct_risk=StringToDouble(f[18]); S[k].nflag=(int)StringToInteger(f[19]); }
      if(ArraySize(f)>=22) { S[k].exitwhy=f[20]; lastBid[k]=StringToDouble(f[21]); }
     }
  }
void LoadBlocks()
  {
   blocksLoaded=(long)TimeLocal();
   if(IsTester() ? !TestUseNewsFile : !UseNewsFile) { newsOK=!UseNewsFile; return; }
   string nfn=(IsTester()?"LBnews\\news_blocks_ea.csv":NewsFile); int nfl=(IsTester()?FILE_COMMON:0);
   string t=""; if(FileIsExist(nfn,nfl)) { int h=FileOpen(nfn,FILE_READ|FILE_BIN|FILE_SHARE_READ|nfl); if(h!=INVALID_HANDLE) { uchar a[]; int sz=(int)FileSize(h); if(sz>0) { FileReadArray(h,a,0,sz); t=CharArrayToString(a,0,sz,CP_UTF8); } FileClose(h); } } if(t=="") { newsOK=false; nb=0; return; }
   string lines[]; int n=StringSplit(t,'\n',lines); ArrayResize(bS,n); ArrayResize(bE,n); ArrayResize(bY,n); nb=0;
   for(int i=0;i<n;i++)
     {
      string f[]; if(StringSplit(lines[i],',',f)<3) continue; if(StringGetCharacter(f[0],0)<'0'||StringGetCharacter(f[0],0)>'9') continue;
      bS[nb]=StringToInteger(f[0]); bE[nb]=StringToInteger(f[1]); bY[nb]=f[2]; nb++;
     }
   newsOK=true;
  }
bool NewsBlocked(int k,datetime now)
  {
   for(int i=0;i<nb;i++) if((long)now>=bS[i] && (long)now<bE[i] && (bY[i]=="ALL" || StringFind(bY[i],SYM[k])>=0)) return true;
   return false;
  }
bool FilterBlocked(int k,datetime now)
  {
   if(!BADF[k]) return false;
   MqlDateTime a; TimeToStruct(AmsT(now),a);
   return (a.hour==10 || a.day_of_week==2);
  }

//---------------- trading ----------------
bool TradedToday(int k,datetime now)
  {
   long mg=MagicBase+k; int off=SrvOff();
   for(int i=PositionsTotal()-1;i>=0;i--) { ulong t=PositionGetTicket(i); if(t>0 && PositionGetInteger(POSITION_MAGIC)==mg && PositionGetString(POSITION_SYMBOL)==SYM[k]) return true; }
   if(!HistorySelect(LondonMidUTC(now)+off,TimeTradeServer()+3600)) return false;
   for(int i=HistoryDealsTotal()-1;i>=0;i--)
     { ulong d=HistoryDealGetTicket(i); if(d>0 && HistoryDealGetInteger(d,DEAL_MAGIC)==mg && HistoryDealGetString(d,DEAL_SYMBOL)==SYM[k] && HistoryDealGetInteger(d,DEAL_ENTRY)==DEAL_ENTRY_IN) return true; }
   return false;
  }
bool PosOpen(int k)
  {
   long mg=MagicBase+k;
   for(int i=PositionsTotal()-1;i>=0;i--) { ulong t=PositionGetTicket(i); if(t>0 && PositionGetInteger(POSITION_MAGIC)==mg && PositionGetString(POSITION_SYMBOL)==SYM[k]) { if(S[k].posid==0) S[k].posid=(ulong)PositionGetInteger(POSITION_IDENTIFIER); return true; } }
   return false;
  }
bool ComputeRange(int k,datetime now)
  {
   datetime mid=LondonMidUTC(now); int off=SrvOff(); MqlRates r[];
   int n=CopyRates(SYM[k],PERIOD_M15,mid+off,mid+7*3600+off-1,r);
   if(n<8) return false;
   double hi=-DBL_MAX, lo=DBL_MAX; for(int i=0;i<n;i++) { hi=MathMax(hi,r[i].high); lo=MathMin(lo,r[i].low); }
   if(hi<=lo) return false; S[k].rh=hi; S[k].rl=lo; return true;
  }
void Enter(int k,int side,MqlTick &t,datetime now)
  {
   string s=SYM[k];
   double price=(side>0?t.ask:t.bid), sl=(side>0?S[k].rl:S[k].rh);
   if((side>0 && sl>=t.bid) || (side<0 && sl<=t.ask)) { S[k].status=3; S[k].note="invalid stop vs price"; SaveState(); EEvent(k,"reject",StringFormat("invalid stop vs price: side %d bid %.5f ask %.5f sl %.5f",side,t.bid,t.ask,sl)); return; }
   double eq=AccountInfoDouble(ACCOUNT_EQUITY), risk=eq*RiskPct/100.0, loss1=0;
   if(!OrderCalcProfit(side>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,s,1.0,price,sl,loss1) || loss1==0) { Print("calcprofit fail ",s); Skip(k,"OrderCalcProfit failed - entry retried on the next tick"); return; }
   loss1=MathAbs(loss1);
   double cs=SymbolInfoDouble(s,SYMBOL_TRADE_CONTRACT_SIZE);
   double notional1=(SymbolInfoString(s,SYMBOL_CURRENCY_BASE)=="USD"? cs : price*cs);
   double lots=MathMin(risk/loss1, eq*LEV[k]/notional1);
   double st=SymbolInfoDouble(s,SYMBOL_VOLUME_STEP), vmin=SymbolInfoDouble(s,SYMBOL_VOLUME_MIN), vmax=SymbolInfoDouble(s,SYMBOL_VOLUME_MAX);
   lots=MathMin(MathFloor(lots/st+1e-9)*st,vmax);
   S[k].side=side; S[k].intended=(side>0?S[k].rh:S[k].rl); S[k].trig=t.bid; S[k].spread=t.ask-t.bid; S[k].sl=sl; S[k].tp=0;
   S[k].sig_utc=(long)now; S[k].tday=S[k].day; S[k].posid=0; S[k].note="";
   bool shadow=false;
   if(lots<vmin-1e-9)
     {
      if(MinLotPolicy==1) { lots=vmin; S[k].note=StringFormat("min lot used (%.2f%% risk)",100*loss1*vmin/eq); }
      else if(loss1*vmin<=eq*MaxMinLotRiskPct/100.0) { lots=vmin; S[k].note="min lot used"; }
      else { shadow=true; S[k].note=StringFormat("shadow: min lot risk %.2f%% > %.2f%%",100*loss1*vmin/eq,MaxMinLotRiskPct); }
     }
   if(shadow)
     {
      double ul=risk/loss1; S[k].lots=ul; S[k].risk_usd=risk; S[k].fill=price; S[k].pct_risk=100.0*risk/eq;
      if(TPR[k]>0) S[k].tp=price+side*TPR[k]*MathAbs(price-sl);
      S[k].status=4; SaveState(); Print("SHADOW entry ",s," side ",side," @",price," ",S[k].note); return;
     }
   S[k].lots=lots; S[k].risk_usd=loss1*lots; S[k].pct_risk=100.0*S[k].risk_usd/eq; S[k].status=2; SaveState();     // persisted BEFORE sending -> no duplicate after a crash
   trade.SetExpertMagicNumber(MagicBase+k); trade.SetTypeFillingBySymbol(s); trade.SetDeviationInPoints(50);
   string cmt=StringFormat("LB %s %d",s,S[k].day);
   bool ok=(side>0? trade.Buy(lots,s,0,sl,0,cmt) : trade.Sell(lots,s,0,sl,0,cmt));
   uint rc=trade.ResultRetcode();
   if(!ok || (rc!=TRADE_RETCODE_DONE && rc!=TRADE_RETCODE_PLACED && rc!=TRADE_RETCODE_DONE_PARTIAL))
     { Sleep(500); if(PosOpen(k)) { S[k].note="send reported error but position exists"; SaveState(); return; }
       S[k].status=3; S[k].note=StringFormat("order rejected rc=%u",rc); SaveState(); Print("REJECT ",s," rc ",rc); EEvent(k,"reject",S[k].note); return; }
   S[k].fill=trade.ResultPrice(); ulong deal=trade.ResultDeal();
   if(deal>0 && HistoryDealSelect(deal)) S[k].posid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   if(S[k].posid==0) PosOpen(k);
   if(S[k].fill<=0 && PositionSelectByTicket(S[k].posid)) S[k].fill=PositionGetDouble(POSITION_PRICE_OPEN);
   if(OrderCalcProfit(side>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,s,lots,S[k].fill,sl,loss1)) { S[k].risk_usd=MathAbs(loss1); S[k].pct_risk=100.0*S[k].risk_usd/eq; }
   if(TPR[k]>0)
     { S[k].tp=NormalizeDouble(S[k].fill+side*TPR[k]*MathAbs(S[k].fill-sl),(int)SymbolInfoInteger(s,SYMBOL_DIGITS));
       if(!trade.PositionModify(S[k].posid,sl,S[k].tp)) Print("TP modify failed ",trade.ResultRetcode()); }
   SaveState(); Print("ENTRY ",s," side ",side," lots ",lots," fill ",S[k].fill," sl ",sl," tp ",S[k].tp);
  }
void ManageOpen(int k,datetime now,int day,int lmin)
  {
   string s=SYM[k];
   bool flatTime=(lmin>=1020 || day!=S[k].tday) && !(IsTester() && TestNoFlat);
   if(S[k].status==2)
     {
      if(PosOpen(k))
        { if(flatTime) { if(!trade.PositionClose(S[k].posid)) Print("close fail ",trade.ResultRetcode()); } return; }
      if(S[k].posid==0) { if(!TradedToday(k,now)) { S[k].status=3; S[k].note="no position found after restart"; SaveState(); } else { S[k].status=3; S[k].note="position closed while EA was offline; see MT5 history"; SaveState(); } return; }
      if(!HistorySelectByPosition(S[k].posid)) return;
      double pnl=0, px=0; long tx=0; string why="other"; bool out=false;
      for(int i=0;i<HistoryDealsTotal();i++)
        { ulong d=HistoryDealGetTicket(i); pnl+=HistoryDealGetDouble(d,DEAL_PROFIT)+HistoryDealGetDouble(d,DEAL_COMMISSION)+HistoryDealGetDouble(d,DEAL_SWAP)+HistoryDealGetDouble(d,DEAL_FEE);
          long en=HistoryDealGetInteger(d,DEAL_ENTRY);
          if(en==DEAL_ENTRY_OUT || en==DEAL_ENTRY_OUT_BY)
            { out=true; px=HistoryDealGetDouble(d,DEAL_PRICE); tx=(long)HistoryDealGetInteger(d,DEAL_TIME)-SrvOff(); long rs=HistoryDealGetInteger(d,DEAL_REASON);
              why=(StringLen(S[k].exitwhy)>0?S[k].exitwhy:rs==DEAL_REASON_SL?"stop":(rs==DEAL_REASON_TP?"tp":(rs==DEAL_REASON_EXPERT?"flat_17h_london":(rs==DEAL_REASON_SO?"stop_out":"manual/other")))); } }
      if(!out) return;
      LogTrade(k,"real",tx,px,why,pnl); S[k].status=3; S[k].exitwhy=""; SaveState();
      return;
     }
   if(S[k].status==4)
     {
      MqlTick t; if(!SymbolInfoTick(s,t)) return;
      int sd=S[k].side; double px=0; string why="";
      if(sd>0) { if(t.bid<=S[k].sl) { px=t.bid; why="stop"; } else if(S[k].tp>0 && t.bid>=S[k].tp) { px=S[k].tp; why="tp"; } }
      else     { if(t.ask>=S[k].sl) { px=t.ask; why="stop"; } else if(S[k].tp>0 && t.ask<=S[k].tp) { px=S[k].tp; why="tp"; } }
      if(why=="" && flatTime) { px=(sd>0?t.bid:t.ask); why="flat_17h_london"; }
      if(why=="") return;
      double pnl=0; if(OrderCalcProfit(sd>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,s,S[k].lots,S[k].fill,px,pnl)) {}
      LogTrade(k,"shadow",(long)now,px,why,pnl); S[k].status=3; SaveState();
     }
  }
string HM(long u) { return TimeToString(LondonT((datetime)u),TIME_MINUTES); }   // London HH:MM
void EEvent(int k,string ev,string detail)
  {
   string d=detail; StringReplace(d,",",";"); MqlTick t; double b=0; if(SymbolInfoTick(SYM[k],t)) b=t.bid;
   AppendLine("entry_events.csv","time_ams,account,symbol,event,detail,bid,range_low,range_high\n",
      StringFormat("%s,%s,%s,%s,%s,%.10g,%.10g,%.10g\n",AmsStr((long)NowUTC()),AccountLabel,SYM[k],ev,d,b,S[k].rl,S[k].rh));
   Print("ENTRYLOG ",SYM[k]," ",ev," ",detail);
  }
// a skipped entry is logged when its reason changes, and at most every 900 s for the same reason
void Skip(int k,string why) { long n=(long)NowUTC(); if(why==lastSkip[k] && n-lastSkipT[k]<900) return; lastSkip[k]=why; lastSkipT[k]=n; EEvent(k,"skip",why); }
bool Beyond(int k) { MqlTick t; if(S[k].rh<=0 || !SymbolInfoTick(SYM[k],t) || t.bid<=0) return false; return t.bid>=S[k].rh || t.bid<=S[k].rl; }
void SkipIfBeyond(int k,string why) { if(S[k].status==1 && Beyond(k)) Skip(k,"price beyond the range but "+why); }
void OpenGap(int k,long st) { if(gapFrom[k]==0 || (gapFrom[k]>0 && st<gapFrom[k])) gapFrom[k]=st; }
// First unblocked M1 bar in [fromU,toU) (clipped to 07:00-12:00 London) whose high/low reached the range, as the backtest
// (M15 stop entry at max(open, level) in the first unblocked bar that touches it) would see it.
// Returns -1 = M1 history does not yet cover the interval (retry), 0 = none, 1 = found (whenU = bar start UTC, px, side).
int BreachScan(int k,datetime now,long fromU,long toU,long &whenU,double &px,int &side)
  {
   long w0=(long)LondonMidUTC(now)+7*3600, w1=w0+5*3600; int off=SrvOff();
   long a=(fromU>w0?fromU:w0); a-=a%60; long b=(toU<w1?toU:w1); b-=b%60;
   whenU=0; px=0; side=0;
   if(b<=a) return 0;
   MqlRates r[]; int n=CopyRates(SYM[k],PERIOD_M1,(datetime)(a+off),(datetime)(b+off-1),r);
   if(n<=0) return -1;
   if((long)r[n-1].time-off < b-180) return -1;
   for(int i=0;i<n;i++)
     { long bu=(long)r[i].time-off; if(bu<a || bu>=b) continue; if(NewsBlocked(k,(datetime)bu) || FilterBlocked(k,(datetime)bu)) continue;
       bool up=(r[i].high>=S[k].rh), dn=(r[i].low<=S[k].rl);
       if(!up && !dn) continue;
       if(up && dn) { up=(MathAbs(S[k].rh-r[i].open)<=MathAbs(r[i].open-S[k].rl)); dn=!up; }
       whenU=bu; side=(up?1:-1); px=(up?MathMax(r[i].open,S[k].rh):MathMin(r[i].open,S[k].rl)); return 1; }
   return 0;
  }
// Window end: the note says what the M1 bars show, not just "no breakout".
void WindowEnd(int k,datetime now,int lmin)
  {
   long w0=(long)LondonMidUTC(now)+7*3600, w=0; double px=0; int sd=0; int dg=(int)SymbolInfoInteger(SYM[k],SYMBOL_DIGITS);
   int rs=BreachScan(k,now,w0,w0+5*3600,w,px,sd);
   if(rs<0 && lmin<780) return;       // wait up to 13:00 London for the M1 history (e.g. right after a reconnect); no entries after 12:00
   if(rs==0) S[k].note="no breakout 07:00-12:00 London (checked on M1 bars)";
   else if(rs>0) S[k].note=StringFormat("window closed without entry: first unblocked %s breakout at %s London (%s); last skip: %s",(sd>0?"long":"short"),HM(w),DoubleToString(px,dg),
                                        (lastSkip[k]==""?"none logged - EA was not running or not connected then":lastSkip[k]));
   else S[k].note="window closed; M1 history incomplete - breakout status unknown";
   S[k].status=3; SaveState(); EEvent(k,"window_end",S[k].note);
  }
double ATR(int k) { double b[]; if(atrH[k]==INVALID_HANDLE || CopyBuffer(atrH[k],0,1,1,b)<1) return 0; return b[0]; }
double DayLossPct() { if(dayStartEq<=0) return 0; return 100.0*(dayStartEq-AccountInfoDouble(ACCOUNT_EQUITY))/dayStartEq; }
void AppendLine(string f,string hdr,string line) { string cur=ReadAll(f); if(cur=="") cur=hdr; AtomicWrite(f,cur+line); }
void GEvent(string type,string sym,string detail,double thr,double val)
  {
   string d=detail; StringReplace(d,",",";");
   AppendLine("guardian_events.csv","time_ams,account,type,symbol,detail,threshold,value,equity,day_start_equity\n",
      StringFormat("%s,%s,%s,%s,%s,%.5f,%.5f,%.2f,%.2f\n",AmsStr((long)NowUTC()),AccountLabel,type,sym,d,thr,val,AccountInfoDouble(ACCOUNT_EQUITY),dayStartEq));
   Print("GUARDIAN ",type," ",sym," ",detail);
  }
void SaveDay() { AtomicWrite("day_start.txt",StringFormat("%d|%.2f\n",dayStartDate,dayStartEq)); GlobalVariableSet("LB_daystart_"+AccountLabel,dayStartEq); }
void LoadDay() { string t=ReadAll("day_start.txt"); string f[]; if(StringSplit(t,'|',f)>=2) { dayStartDate=(int)StringToInteger(f[0]); dayStartEq=StringToDouble(f[1]); } }
void GapExit(int k,string why,double thr,double val)
  {
   string s=SYM[k]; S[k].exitwhy="gap exit ("+why+")"; SaveState();
   GEvent("gap_exit",s,why,thr,val);
   if(S[k].status==2) { if(PosOpen(k)) { if(!trade.PositionClose(S[k].posid)) Print("gap close failed ",trade.ResultRetcode()); } }
   else if(S[k].status==4)
     { MqlTick t; SymbolInfoTick(s,t); double px=(S[k].side>0?t.bid:t.ask), pnl=0;
       OrderCalcProfit(S[k].side>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,s,S[k].lots,S[k].fill,px,pnl);
       LogTrade(k,"shadow",(long)NowUTC(),px,S[k].exitwhy,pnl); S[k].status=3; S[k].exitwhy=""; SaveState(); }
  }
void GapCheck(int k)
  {
   string s=SYM[k]; MqlTick t; if(!SymbolInfoTick(s,t) || t.bid<=0) return;
   double a=ATR(k); double thr=GapATRMult*a; thrNow[k]=thr;
   datetime bt=iTime(s,PERIOD_M15,0); bool newbar=(bt!=lastBar[k]); 
   if((S[k].status==2 || S[k].status==4) && a>0 && StringLen(S[k].exitwhy)==0)
     {
      int sd=S[k].side; double m=MathMax(t.ask-t.bid,SLGapATRMult*a); string why=""; double val=0;
      if(sd>0 && S[k].sl>0 && t.bid<S[k].sl-m) { why=StringFormat("price through SL: bid %.5f < SL %.5f",t.bid,S[k].sl); val=S[k].sl-t.bid; }
      if(sd<0 && S[k].sl>0 && t.ask>S[k].sl+m) { why=StringFormat("price through SL: ask %.5f > SL %.5f",t.ask,S[k].sl); val=t.ask-S[k].sl; }
      if(why=="" && lastBid[k]>0 && MathAbs(t.bid-lastBid[k])>thr) { why=StringFormat("tick jump %.5f -> %.5f",lastBid[k],t.bid); val=MathAbs(t.bid-lastBid[k]); }
      if(why=="" && newbar && lastBar[k]>0) { double o=iOpen(s,PERIOD_M15,0), c=iClose(s,PERIOD_M15,1); if(MathAbs(o-c)>thr) { why=StringFormat("M15 bar-open gap %.5f -> %.5f",c,o); val=MathAbs(o-c); } }
      if(why!="") GapExit(k,why,thr,val);
     }
   lastBid[k]=t.bid; if(newbar) lastBar[k]=bt;
  }
void WriteHalt(string reason,double eq,double loss,string closed)
  {
   datetime now=NowUTC();
   string j=StringFormat("{\n \"account\": \"%s\",\n \"reason\": \"%s\",\n \"time_amsterdam\": \"%s\",\n \"time_utc\": \"%s\",\n \"day_start_equity\": %.2f,\n \"equity_at_trigger\": %.2f,\n \"day_loss_pct\": %.2f,\n \"limit_pct\": %.2f,\n \"positions_closed\": [%s],\n \"clear\": \"manual only - see live/README.md\"\n}\n",
      AccountLabel,reason,AmsStr((long)now),Iso((long)now),dayStartEq,eq,loss,DailyLossPct,closed);
   AtomicWrite("halt.json",j);
  }
void Halt(string reason,double eq,double loss)
  {
   halted=true; GlobalVariableSet(HGV,(double)NowUTC());
   string closed="";
   for(int i=PositionsTotal()-1;i>=0;i--)
     { ulong t=PositionGetTicket(i); if(t==0) continue; string ps=PositionGetString(POSITION_SYMBOL); double v=PositionGetDouble(POSITION_VOLUME), pr=PositionGetDouble(POSITION_PROFIT);
       for(int k=0;k<2;k++) if(SYM[k]==ps && PositionGetInteger(POSITION_MAGIC)==MagicBase+k) { S[k].exitwhy="halt close"; }
       bool ok=trade.PositionClose(t);
       closed+=StringFormat("%s{\"ticket\": %I64u, \"symbol\": \"%s\", \"volume\": %.2f, \"floating_pnl\": %.2f, \"closed\": %s}",(closed==""?"":", "),t,ps,v,pr,(ok?"true":"false")); }
   for(int k=0;k<2;k++) if(S[k].status==4)
     { MqlTick tk; SymbolInfoTick(SYM[k],tk); double px=(S[k].side>0?tk.bid:tk.ask), pnl=0; OrderCalcProfit(S[k].side>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,SYM[k],S[k].lots,S[k].fill,px,pnl);
       LogTrade(k,"shadow",(long)NowUTC(),px,"halt close",pnl); S[k].status=3; }
   for(int k=0;k<2;k++) if(S[k].status==0 || S[k].status==1) { S[k].status=3; S[k].note="HALTED"; }
   SaveState(); WriteHalt(reason,eq,loss,closed);
   AppendLine("trades.csv",HDR,StringFormat("%s,,ALL,,,,,,,,,,,,,HALT: %s (equity %.2f; day start %.2f),halt,%s,,%s,,,halt\n",AmsStr((long)NowUTC()),reason,eq,dayStartEq,AccountLabel,Iso((long)NowUTC())));
   GEvent("halt","ALL",reason,DailyLossPct,loss);
  }
void Guardian()
  {
   datetime now=NowUTC(); MqlDateTime a; TimeToStruct(AmsT(now),a); int d=a.year*10000+a.mon*100+a.day;
   double eq=AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq>0 && d!=dayStartDate) { dayStartDate=d; dayStartEq=eq; SaveDay(); GEvent("day_start","ALL",StringFormat("Amsterdam day %d",d),DailyLossPct,eq); }
   if(!halted && dayStartEq>0 && DayLossPct()>=DailyLossPct) Halt(StringFormat("daily loss %.2f%% >= limit %.2f%%",DayLossPct(),DailyLossPct),eq,DayLossPct());
   for(int k=0;k<2;k++) GapCheck(k);
  }
void Process(int k)
  {
   string s=SYM[k]; datetime now=NowUTC();
   MqlDateTime L; TimeToStruct(LondonT(now),L); int day=L.year*10000+L.mon*100+L.day, lmin=L.hour*60+L.min;
   if(S[k].status==2 || S[k].status==4) ManageOpen(k,now,day,lmin);
   if(IsTester() && TestEntryUTC>0 && !testDone && k==TestSymbol && now>=TestEntryUTC && S[k].status!=2 && S[k].status!=4)
     { testDone=true; MqlTick tt; double a=ATR(k);
       if(SymbolInfoTick(s,tt) && a>0) { S[k].day=day; S[k].tday=day; S[k].rh=(TestSide>0?tt.bid:tt.ask+TestSLATR*a); S[k].rl=(TestSide>0?tt.bid-TestSLATR*a:tt.bid);
         Print("TEST forced entry ",s," side ",TestSide," SL dist ",TestSLATR*a); Enter(k,TestSide,tt,now); S[k].note="TEST forced entry"; SaveState(); } }
   if(halted || (IsTester() && TestOnly)) return;
    if(S[k].day!=day && S[k].status!=2 && S[k].status!=4)
      { if(S[k].status==1) EEvent(k,"day_rolled_armed",StringFormat("London day %d was still armed at the day change - the EA was not running over the 12:00 London window end",S[k].day));
        gapFrom[k]=0; gapScanT0[k]=0; missBar[k]=0; missSide[k]=0; lastSkip[k]=""; lastSkipT[k]=0;
        S[k].day=day; S[k].status=0; S[k].rh=0; S[k].rl=0; S[k].side=0; S[k].posid=0; S[k].note=""; S[k].nflag=0; S[k].pct_risk=0; SaveState(); }
   if(L.day_of_week==0 || L.day_of_week==6) return;
    if(!timeOK) { if(lmin>=420 && lmin<720) { int c=StringFind(guardWhy,":"); SkipIfBeyond(k,"time guard: "+(c>0?StringSubstr(guardWhy,0,c):guardWhy)); } return; }   // time guard: no range building, no entries (guardian exits run in Guardian()/ManageOpen above)
    if(S[k].status!=0 && S[k].status!=1) { gapFrom[k]=0; gapScanT0[k]=0; }
   if(S[k].status==1 && lmin>=420 && lmin<720 && armOff[k]!=SrvOff() && !(IsTester() && TestGuardBypass)) // range built before a restart or with another offset -> rebuild from bars
     { S[k].status=0; S[k].rh=0; S[k].rl=0; Print("TIMEGUARD rebuilding ",s," range (built with offset ",(armOff[k]==INT_MIN?"unknown":DoubleToString(armOff[k]/3600.0,1)),", now ",SrvOff()/3600.0,")"); }
   if(S[k].status==0 && lmin>=420 && lmin<720)
     {
      if(TradedToday(k,now)) { S[k].status=3; S[k].note="already traded today (history)"; SaveState(); return; }
      if(ComputeRange(k,now)) { S[k].status=1; armOff[k]=SrvOff(); gapFrom[k]=-1; SaveState(); Print("ARMED ",s," day ",day," range ",S[k].rl," - ",S[k].rh); }
     }
    if(S[k].status==1)
      {
       if(lmin>=720) { WindowEnd(k,now,lmin); return; }
       int dg=(int)SymbolInfoInteger(s,SYMBOL_DIGITS);
       MqlTick t; if(!SymbolInfoTick(s,t) || t.bid<=0) { Skip(k,"no quote (SymbolInfoTick failed)"); return; }
       if(t.time < (datetime)(now+SrvOff()-300))     // stale quote: per-symbol stall -> outage, re-checked when quotes resume
         { if(gapFrom[k]==0) gapFrom[k]=(long)t.time-SrvOff(); Skip(k,StringFormat("stale quote: last %s tick is %I64d s old",s,(long)(now+SrvOff())-(long)t.time)); return; }
       if(gapFrom[k]!=0)                             // outage or late arm: re-check the gap on M1 bars before any entry
         {
          long from=(gapFrom[k]<0?(long)LondonMidUTC(now)+7*3600:gapFrom[k]), w=0; double px=0; int sd=0;
          int rs=BreachScan(k,now,from,(long)now,w,px,sd);
          if(rs<0)
            { if(gapScanT0[k]==0) gapScanT0[k]=(long)now;
              if((long)now-gapScanT0[k]<300) { Skip(k,"waiting for M1 history to re-check the gap since "+HM(from)+" London"); return; }
              EEvent(k,"gap_unverified","M1 history still incomplete after 300 s for the gap since "+HM(from)+" London - continuing with live entries"); rs=0; }
          gapFrom[k]=0; gapScanT0[k]=0;
          if(rs>0)
            { long bar=w-(w%900), cur=(long)now-((long)now%900);
              if(bar<cur)
                { S[k].status=3; S[k].note=StringFormat("missed: %s breakout at %s London (%s) while the EA could not trade (%s-%s London) - not chased; the backtest entered in that M15 bar",
                     (sd>0?"long":"short"),HM(w),DoubleToString(px,dg),HM(from),HM(now));
                  SaveState(); EEvent(k,"missed",S[k].note); Print("MISSED ",s," ",S[k].note); return; }
              missBar[k]=bar; missSide[k]=sd;
              EEvent(k,"gap_breakout_current_bar",StringFormat("%s breakout at %s London during the gap is in the current M15 bar - entry still allowed until %s London (same side only)",(sd>0?"long":"short"),HM(w),HM(bar+900)));
            }
          else if((long)now-from>=60) EEvent(k,"gap_checked",StringFormat("no unblocked breakout %s-%s London - still armed",HM(from),HM(now)));
         }
       if(missBar[k]>0 && (long)now>=missBar[k]+900)
         { S[k].status=3; S[k].note=StringFormat("missed: %s breakout at %s London happened during an outage and no entry was possible before that M15 bar ended - not chased",(missSide[k]>0?"long":"short"),HM(missBar[k]));
           SaveState(); EEvent(k,"missed",S[k].note); Print("MISSED ",s," ",S[k].note); return; }
       if(NewsBlocked(k,now)) { if(!(S[k].nflag&1)) { S[k].nflag|=1; SaveState(); } SkipIfBeyond(k,"news block"); return; }
       if(FilterBlocked(k,now)) { SkipIfBeyond(k,"USDJPY filter (10:00-10:59 Amsterdam or Tuesday)"); return; }
       if(TradedToday(k,now)) { S[k].status=3; S[k].note="already traded today (history)"; SaveState(); EEvent(k,"skip",S[k].note); return; }
       int want=(t.bid>=S[k].rh?1:(t.bid<=S[k].rl?-1:0));
       if(want!=0 && missBar[k]>0 && want!=missSide[k]) { Skip(k,"opposite side to the gap breakout in this M15 bar"); return; }
       if(want>0) Enter(k,1,t,now); else if(want<0) Enter(k,-1,t,now);
      }
  }

int OnInit()
  {
   DIR=FilesDir;
   if(IsTester()) { DIR="LBtest"; FF=FILE_COMMON; }
   GVN="LB_owner_"+AccountLabel; GlobalVariableSet(GVN,(double)ChartID());   // newest instance owns the account; older duplicates remove themselves
   for(int k=0;k<2;k++) { ZeroMemory(S[k]); S[k].note=""; S[k].exitwhy=""; SymbolSelect(SYM[k],true); }
   if(!IsTester()) LoadState();
   if(!IsTester() && AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO) { Print("NOT A DEMO ACCOUNT - refusing to run"); return INIT_FAILED; }
   for(int k=0;k<2;k++) { if(S[k].status==2 && !PosOpen(k) && S[k].posid==0) PosOpen(k); if(S[k].status==1) gapFrom[k]=-1; }
   LoadBlocks();
   for(int k=0;k<2;k++) atrH[k]=iATR(SYM[k],PERIOD_M15,14);
   HGV="LB_HALT_"+AccountLabel; LoadDay();
   if(!IsTester() && FileIsExist(P("clear_halt.txt"),FF) && !FileIsExist(P("halt.json"),FF))
     { GlobalVariableDel(HGV); FileMove(P("clear_halt.txt"),FF,P("cleared_halt_"+IntegerToString((long)TimeGMT())+".txt"),FF|FILE_REWRITE); GEvent("halt_cleared","ALL","manual clear file found and halt.json removed",0,0); }
   halted=GlobalVariableCheck(HGV) || FileIsExist(P("halt.json"),FF);
   if(halted) { if(!GlobalVariableCheck(HGV)) GlobalVariableSet(HGV,(double)TimeGMT());
                if(!FileIsExist(P("halt.json"),FF)) WriteHalt("halt restored from GlobalVariable (halt.json was missing; clear needs clear_halt.txt)",AccountInfoDouble(ACCOUNT_EQUITY),DayLossPct(),"");
                Print("ACCOUNT HALTED - no new trading until manual clear"); }
   GEvent("init","ALL",StringFormat("guardian armed: gap threshold %.2f x ATR(14 M15); SL-gap margin max(spread; %.2f x ATR); daily loss limit %.2f%%; halted=%s",GapATRMult,SLGapATRMult,DailyLossPct,(halted?"yes":"no")),GapATRMult,DailyLossPct);
   EventSetTimer(1);
   SaveState();
   Print("LondonBreakoutLive init: demo=",(AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_DEMO)," offset_h ",SrvOff()/3600.0," news_ok ",newsOK," blocks ",nb);
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason) { EventKillTimer(); SaveState(); }
void Tick()
  {
   if(IsTester() && TestGuardFault==6 && TFault()) return;     // tester: simulated host suspend / hung terminal - nothing runs
   if(!IsTester() && GlobalVariableGet(GVN)!=(double)ChartID()) { Print("another LondonBreakoutLive instance owns ",AccountLabel," - removing this one"); ExpertRemove(); return; }
   long nowU=(long)NowUTC();
   if(lastRunUTC>0 && nowU-lastRunUTC>FREEZE_SEC)      // 1.06: the EA itself did not run (box suspended, terminal hung)
     { string gm=StringFormat("EA did not run for %I64d s (%s-%s London; host or terminal frozen) - breakouts in the gap are re-checked on M1 bars",nowU-lastRunUTC,HM(lastRunUTC),HM(nowU));
       if(IsTester()) Print("GAP ea_gap ",gm); else GEvent("ea_gap","ALL",gm,FREEZE_SEC,(double)(nowU-lastRunUTC));   // tester timer is not 1 s at night -> log only
       for(int k=0;k<2;k++) OpenGap(k,lastRunUTC); }
   lastRunUTC=nowU;
   if((long)TimeLocal()-blocksLoaded>=60) LoadBlocks();
   Guardian();
   string why=""; bool ok=TimeGuard(why); if(IsTester() && TestGuardBypass) { ok=true; why=""; }
   if(!guardKnown || ok!=timeOK)
     { if(ok) GEvent("time_guard_clear","ALL",StringFormat("connected; fresh tick; server offset %.1f h - range building and entries allowed",SrvOff()/3600.0),0,SrvOff()/3600.0);
       else   GEvent("time_guard_block","ALL",why+" - no range building or entries; guardian exits stay active",0,0);
       guardKnown=true; }
   timeOK=ok; guardWhy=why;
   if(!ok) { long st=nowU; if(gTcU>0 && gTcU<st && st-gTcU<86400) st=gTcU; for(int k=0;k<2;k++) OpenGap(k,st); }   // outage starts at the last tick
   for(int k=0;k<2;k++) Process(k);
   if((long)NowUTC()-lastHB>=60) WriteJSON();
  }
void OnTimer() { Tick(); }
void OnTick()  { Tick(); }
