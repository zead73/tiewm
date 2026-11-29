program testwin;

{ Small X client for WM testing: one solid-colour window that logs what the
  WM does to it (one line per event on stdout).
    testwin [-t title] [-w width] [-h height] [-c rrggbb] [-s seconds]
            [-m minw,minh] [-p x,y]   program-specified position (USPosition)
            [-T newtitle,afterseconds]  change the title later
            [-W iconic]               WM_HINTS initial_state = iconic (an app that starts minimized)
            [-U iconic|withdrawn]     never map: leave an unmapped window with that WM_STATE, as a previous WM would
            [-S state[,state...]]     initial _NET_WM_STATE: modal skip_taskbar skip_pager above below sticky demands_attention
            [-I rrggbb[:size][,rrggbb[:size]...]]  set _NET_WM_ICON (solid squares)
            [-J rrggbb,seconds]       replace the icon later (32x32)
            [-C instance,class]       set WM_CLASS
            [-D none|all|notitle|border|title]  set _MOTIF_WM_HINTS decorations before mapping
            [-M mode,seconds]         change _MOTIF_WM_HINTS later (same modes)
            [-y desktop|dock|dockbelow|splash]  set _NET_WM_WINDOW_TYPE (dockbelow also sets STATE_BELOW)
            [-P 0xID]                 mark as transient for that window
            [-i seconds]              iconify itself (XIconifyWindow) after N seconds
            [-G n]                    win_gravity 1-10 (with -p; default Static=10, 0 = leave unset = NorthWest)
            [-Q seconds]              set the WM_HINTS urgency bit after N seconds
            [-a minx:miny,maxx:maxy]  aspect-ratio hints (width:height)
            [-L self|0xID]            set WM_CLIENT_LEADER (self = this window)
            [-N time[,h]]             set _NET_WM_USER_TIME (,h = on a helper window named by _NET_WM_USER_TIME_WINDOW)
            [-O t,b,l,r]              set _NET_WM_FULLSCREEN_MONITORS before mapping
            [-o t,b,l,r,seconds]      ask for it by client message later
            [-B left,right,height]    bottom strut of that height over x left..right (use with -y dock)
            [-K rrggbb]               an icon only as WM_HINTS icon_pixmap (16x16)
            [-H]                      hung app: ignores WM_DELETE_WINDOW and never answers _NET_WM_PING
            [-X]                      before mapping, send _NET_REQUEST_FRAME_EXTENTS and report the reply
            [-R dir]                  on a button press send _NET_WM_MOVERESIZE with that direction (0-11)
            [-n]                      ignore WM_DELETE_WINDOW (do not advertise it)
  Defaults: "testwin" 300x200 ff00ff, runs 30 s. Exits 0 on WM_DELETE_WINDOW. }

{$mode objfpc}{$H+}

uses
  SysUtils, Classes, BaseUnix, ctypes, x, xlib, xutil, xatom;

{ the Nth (0-based) comma-separated field }
function Field(S: string; N: Integer): string;
var
  P: Integer;
begin
  repeat
    P := Pos(',', S);
    if P = 0 then P := Length(S) + 1;
    Result := Copy(S, 1, P - 1);
    Delete(S, 1, P);
    Dec(N);
  until N < 0;
end;

function ReadHostFile: string;
var
  F: Text;
begin
  Result := '';
  AssignFile(F, '/etc/hostname');
  {$I-}
  Reset(F);
  {$I+}
  if IOResult = 0 then begin ReadLn(F, Result); CloseFile(F); end;
end;

var
  Dpy: PDisplay;
  Win: TWindow;
  Ev, Msg: TXEvent;
  Title, NewTitle: string;
  W, H, Secs, MinW, MinH, PosX, PosY, ChangeAfter, IconifyAfter: Integer;
  ParentId: QWord;
  Iconified: Boolean;
  WinType: string;
  MotifMode, MotifLater: string;
  ClassInst, ClassName: string;
  IconSpec, IconLater, StateSpec, HintState, UnmappedMode: string;
  MoveResizeDir, Gravity: Integer;
  AskExtents, Hang: Boolean;
  HostName: string;
  Prop: TXTextProperty;
  UrgentAfter: Integer;
  LeaderSpec: string;
  UserSpec, FsSpec, FsLater, StrutSpec, PixSpec: string;
  FsSent: Boolean;
  K: Integer;
  Helper: TWindow;
  HelperVal: array[0..11] of culong;
  Pm: TPixmap;
  PGc: TGC;
  ALeader: TAtom;
  LeaderWin: TWindow;
  UrgentDone: Boolean;
  AspSpec: string;
  WmPing: TAtom;
  Prots: array[0..1] of TAtom;
  ExtTry, ExtFmt: Integer;
  ExtType, ExtN, ExtAfter: culong;
  ExtProp: PCULong;
  WmHints: TXWMHints;
  WmStateProp: array[0..1] of culong;
  AWmState: TAtom;
  IconAfter: Integer;
  IconChanged: Boolean;
  CHint: TXClassHint;
  MotifAfter: Integer;
  MotifChanged: Boolean;
  AMotif: TAtom;
  AType, ATypeDock, AState, ABelow: TAtom;
  Col: LongWord;
  HavePos, NoDelete: Boolean;
  Hints: TXSizeHints;
  WmDelete, WmProtocols: TAtom;
  T0, Now_: Int64;
  Changed: Boolean;
  I: Integer;
  S, Opt: string;
  P: Integer;

procedure Say(const Msg: string);
begin
  WriteLn(Msg);
  Flush(Output);
end;

procedure SetStates(Dpy: PDisplay; Win: TWindow; const Spec: string);
var
  Parts: TStringList;
  Arr: array of TAtom;
  I: Integer;
begin
  Parts := TStringList.Create;
  try
    Parts.Delimiter := ',';
    Parts.StrictDelimiter := True;
    Parts.DelimitedText := Spec;
    SetLength(Arr, Parts.Count);
    for I := 0 to Parts.Count - 1 do
      Arr[I] := XInternAtom(Dpy, PChar('_NET_WM_STATE_' + UpperCase(Parts[I])), 0);
    if Length(Arr) > 0 then
      XChangeProperty(Dpy, Win, XInternAtom(Dpy, '_NET_WM_STATE', 0), XA_ATOM, 32, PropModeReplace,
        PByte(@Arr[0]), Length(Arr));
  finally
    Parts.Free;
  end;
end;

procedure SetIcons(Dpy: PDisplay; Win: TWindow; const Spec: string);
var
  Parts: TStringList;
  Arr: array of culong;
  I, J, Sz, N, Q: Integer;
  Col: LongWord;
  Item: string;
  A: TAtom;
begin
  Parts := TStringList.Create;
  try
    Parts.Delimiter := ',';
    Parts.StrictDelimiter := True;
    Parts.DelimitedText := Spec;
    SetLength(Arr, 0);
    for I := 0 to Parts.Count - 1 do
    begin
      Item := Parts[I];
      Sz := 16;
      Q := Pos(':', Item);
      if Q > 0 then begin Sz := StrToInt(Copy(Item, Q + 1, 9)); Item := Copy(Item, 1, Q - 1); end;
      Col := LongWord($FF000000) or LongWord(StrToInt('$' + Item));
      N := Length(Arr);
      SetLength(Arr, N + 2 + Sz * Sz);
      Arr[N] := Sz;
      Arr[N + 1] := Sz;
      for J := 0 to Sz * Sz - 1 do Arr[N + 2 + J] := Col;
    end;
    if Length(Arr) = 0 then Exit;
    A := XInternAtom(Dpy, '_NET_WM_ICON', 0);
    XChangeProperty(Dpy, Win, A, XA_CARDINAL, 32, PropModeReplace, PByte(@Arr[0]), Length(Arr));
  finally
    Parts.Free;
  end;
end;

procedure SetMotif(Dpy: PDisplay; Win: TWindow; const Mode: string);
var
  V: array[0..4] of culong;
  A: TAtom;
begin
  V[0] := 2; V[1] := 0; V[3] := 0; V[4] := 0;
  if Mode = 'none' then V[2] := 0
  else if Mode = 'all' then V[2] := 1
  else if Mode = 'notitle' then V[2] := 1 or 8
  else if Mode = 'border' then V[2] := 2
  else if Mode = 'title' then V[2] := 8
  else Exit;
  A := XInternAtom(Dpy, '_MOTIF_WM_HINTS', 0);
  XChangeProperty(Dpy, Win, A, A, 32, PropModeReplace, PByte(@V[0]), 5);
end;

begin
  Title := 'testwin'; W := 300; H := 200; Col := $FF00FF; Secs := 30;
  MinW := 0; MinH := 0; HavePos := False; NoDelete := False; NewTitle := ''; ChangeAfter := 0;
  IconifyAfter := -1; ParentId := 0; Iconified := False; WinType := '';
  MotifMode := ''; MotifLater := ''; MotifAfter := 0; MotifChanged := False;
  ClassInst := ''; ClassName := '';
  StateSpec := ''; HintState := ''; UnmappedMode := ''; IconSpec := ''; IconLater := ''; IconAfter := 0; IconChanged := False;
  MoveResizeDir := -1; Gravity := 10; AskExtents := False; Hang := False; UrgentAfter := -1; LeaderSpec := ''; UserSpec := ''; FsSpec := ''; FsLater := ''; StrutSpec := ''; PixSpec := ''; FsSent := False; UrgentDone := False; AspSpec := '';
  I := 1;
  while I <= ParamCount do
  begin
    Opt := ParamStr(I);
    if Opt = '-n' then NoDelete := True
    else if Opt = '-X' then AskExtents := True
    else if Opt = '-H' then Hang := True
    else if I < ParamCount then
    begin
      S := ParamStr(I + 1);
      if Opt = '-t' then Title := S
      else if Opt = '-w' then W := StrToInt(S)
      else if Opt = '-h' then H := StrToInt(S)
      else if Opt = '-c' then Col := LongWord(StrToInt('$' + S))
      else if Opt = '-s' then Secs := StrToInt(S)
      else if Opt = '-m' then
      begin
        P := Pos(',', S); MinW := StrToInt(Copy(S, 1, P - 1)); MinH := StrToInt(Copy(S, P + 1, 99));
      end
      else if Opt = '-p' then
      begin
        P := Pos(',', S); PosX := StrToInt(Copy(S, 1, P - 1)); PosY := StrToInt(Copy(S, P + 1, 99));
        HavePos := True;
      end
      else if Opt = '-y' then WinType := S
      else if Opt = '-D' then MotifMode := S
      else if Opt = '-S' then StateSpec := S
      else if Opt = '-W' then HintState := S
      else if Opt = '-U' then UnmappedMode := S
      else if Opt = '-R' then MoveResizeDir := StrToInt(S)
      else if Opt = '-G' then Gravity := StrToInt(S)
      else if Opt = '-Q' then UrgentAfter := StrToInt(S)
      else if Opt = '-L' then LeaderSpec := S
      else if Opt = '-N' then UserSpec := S
      else if Opt = '-O' then FsSpec := S
      else if Opt = '-o' then FsLater := S
      else if Opt = '-B' then StrutSpec := S
      else if Opt = '-K' then PixSpec := S
      else if Opt = '-a' then AspSpec := S
      else if Opt = '-I' then IconSpec := S
      else if Opt = '-J' then
      begin
        P := Pos(',', S); IconLater := Copy(S, 1, P - 1); IconAfter := StrToInt(Copy(S, P + 1, 99));
      end
      else if Opt = '-C' then
      begin
        P := Pos(',', S); ClassInst := Copy(S, 1, P - 1); ClassName := Copy(S, P + 1, 99);
      end
      else if Opt = '-M' then
      begin
        P := Pos(',', S); MotifLater := Copy(S, 1, P - 1); MotifAfter := StrToInt(Copy(S, P + 1, 99));
      end
      else if Opt = '-P' then ParentId := StrToQWord(S)
      else if Opt = '-i' then IconifyAfter := StrToInt(S)
      else if Opt = '-T' then
      begin
        P := Pos(',', S); NewTitle := Copy(S, 1, P - 1); ChangeAfter := StrToInt(Copy(S, P + 1, 99));
      end
      else begin WriteLn('unknown option ', Opt); Halt(2); end;
      Inc(I);
    end;
    Inc(I);
  end;
  Dpy := XOpenDisplay(nil);
  if Dpy = nil then begin WriteLn('cannot open display'); Halt(1); end;
  Win := XCreateSimpleWindow(Dpy, DefaultRootWindow(Dpy), 0, 0, W, H, 0, 0, Col);
  XStoreName(Dpy, Win, PChar(Title));
  { real apps set WM_CLIENT_MACHINE; wmctrl -l on Debian crashes (segfault) for windows without it }
  HostName := GetEnvironmentVariable('HOSTNAME');
  if HostName = '' then HostName := ReadHostFile;
  if HostName = '' then HostName := 'localhost';
  Prop.value := PByte(PChar(HostName)); Prop.encoding := XA_STRING; Prop.format := 8; Prop.nitems := Length(HostName);
  XSetWMClientMachine(Dpy, Win, @Prop);
  FillChar(Hints, SizeOf(Hints), 0);
  if (AspSpec <> '') then
  begin
    Hints.flags := Hints.flags or PAspect;
    Hints.min_aspect.x := StrToInt(Copy(AspSpec, 1, Pos(':', AspSpec) - 1));
    Hints.min_aspect.y := StrToInt(Copy(AspSpec, Pos(':', AspSpec) + 1, Pos(',', AspSpec) - Pos(':', AspSpec) - 1));
    Hints.max_aspect.x := StrToInt(Copy(Copy(AspSpec, Pos(',', AspSpec) + 1, 99), 1, Pos(':', Copy(AspSpec, Pos(',', AspSpec) + 1, 99)) - 1));
    Hints.max_aspect.y := StrToInt(Copy(Copy(AspSpec, Pos(',', AspSpec) + 1, 99), Pos(':', Copy(AspSpec, Pos(',', AspSpec) + 1, 99)) + 1, 99));
  end;
  if (MinW > 0) or HavePos or (AspSpec <> '') then
  begin
    if MinW > 0 then begin Hints.flags := Hints.flags or PMinSize; Hints.min_width := MinW; Hints.min_height := MinH; end;
    if HavePos then begin Hints.flags := Hints.flags or USPosition; Hints.x := PosX; Hints.y := PosY; end;
    if HavePos and (Gravity > 0) then begin Hints.flags := Hints.flags or PWinGravity; Hints.win_gravity := Gravity; end;
    XSetWMNormalHints(Dpy, Win, @Hints);
  end;
  if HavePos then XMoveWindow(Dpy, Win, PosX, PosY);
  if LeaderSpec <> '' then
  begin
    if LeaderSpec = 'self' then LeaderWin := Win else LeaderWin := TWindow(StrToQWord(LeaderSpec));
    ALeader := XInternAtom(Dpy, 'WM_CLIENT_LEADER', 0);
    XChangeProperty(Dpy, Win, ALeader, XA_WINDOW, 32, PropModeReplace, PByte(@LeaderWin), 1);
  end;
  WmDelete := XInternAtom(Dpy, 'WM_DELETE_WINDOW', 0);
  WmProtocols := XInternAtom(Dpy, 'WM_PROTOCOLS', 0);
  WmPing := XInternAtom(Dpy, '_NET_WM_PING', 0);
  Prots[0] := WmDelete; Prots[1] := WmPing;
  if not NoDelete then XSetWMProtocols(Dpy, Win, @Prots[0], 2);
  if ParentId <> 0 then XSetTransientForHint(Dpy, Win, ParentId);
  if MotifMode <> '' then SetMotif(Dpy, Win, MotifMode);
  if IconSpec <> '' then SetIcons(Dpy, Win, IconSpec);
  if StateSpec = 'empty' then      { a _NET_WM_STATE property that exists but lists no states }
    XChangeProperty(Dpy, Win, XInternAtom(Dpy, '_NET_WM_STATE', 0), XA_ATOM, 32, PropModeReplace, nil, 0)
  else if StateSpec <> '' then SetStates(Dpy, Win, StateSpec);
  if ClassName <> '' then
  begin
    CHint.res_name := PChar(ClassInst);
    CHint.res_class := PChar(ClassName);
    XSetClassHint(Dpy, Win, @CHint);
  end;
  if WinType <> '' then
  begin
    AType := XInternAtom(Dpy, '_NET_WM_WINDOW_TYPE', 0);
    if WinType = 'desktop' then ATypeDock := XInternAtom(Dpy, '_NET_WM_WINDOW_TYPE_DESKTOP', 0)
    else if WinType = 'splash' then ATypeDock := XInternAtom(Dpy, '_NET_WM_WINDOW_TYPE_SPLASH', 0)
    else ATypeDock := XInternAtom(Dpy, '_NET_WM_WINDOW_TYPE_DOCK', 0);
    XChangeProperty(Dpy, Win, AType, XA_ATOM, 32, PropModeReplace, PByte(@ATypeDock), 1);
    if WinType = 'dockbelow' then
    begin
      AState := XInternAtom(Dpy, '_NET_WM_STATE', 0);
      ABelow := XInternAtom(Dpy, '_NET_WM_STATE_BELOW', 0);
      XChangeProperty(Dpy, Win, AState, XA_ATOM, 32, PropModeReplace, PByte(@ABelow), 1);
    end;
  end;
  if HintState = 'iconic' then
  begin
    FillChar(WmHints, SizeOf(WmHints), 0);
    WmHints.flags := StateHint;
    WmHints.initial_state := IconicState;
    XSetWMHints(Dpy, Win, @WmHints);
  end;
  if UserSpec <> '' then
  begin
    Helper := Win;
    if Pos(',h', UserSpec) > 0 then
    begin
      Helper := XCreateSimpleWindow(Dpy, DefaultRootWindow(Dpy), -20, -20, 1, 1, 0, 0, 0);
      HelperVal[0] := Helper;
      XChangeProperty(Dpy, Win, XInternAtom(Dpy, '_NET_WM_USER_TIME_WINDOW', 0), XA_WINDOW, 32, PropModeReplace, PByte(@HelperVal[0]), 1);
    end;
    HelperVal[0] := StrToQWord(Field(UserSpec, 0));
    XChangeProperty(Dpy, Helper, XInternAtom(Dpy, '_NET_WM_USER_TIME', 0), XA_CARDINAL, 32, PropModeReplace, PByte(@HelperVal[0]), 1);
  end;
  if FsSpec <> '' then
  begin
    for K := 0 to 3 do HelperVal[K] := StrToInt(Field(FsSpec, K));
    XChangeProperty(Dpy, Win, XInternAtom(Dpy, '_NET_WM_FULLSCREEN_MONITORS', 0), XA_CARDINAL, 32, PropModeReplace, PByte(@HelperVal[0]), 4);
  end;
  if StrutSpec <> '' then
  begin
    for K := 0 to 11 do HelperVal[K] := 0;
    HelperVal[3] := StrToInt(Field(StrutSpec, 2));
    HelperVal[10] := StrToInt(Field(StrutSpec, 0));
    HelperVal[11] := StrToInt(Field(StrutSpec, 1));
    XChangeProperty(Dpy, Win, XInternAtom(Dpy, '_NET_WM_STRUT_PARTIAL', 0), XA_CARDINAL, 32, PropModeReplace, PByte(@HelperVal[0]), 12);
  end;
  if PixSpec <> '' then
  begin
    Pm := XCreatePixmap(Dpy, DefaultRootWindow(Dpy), 16, 16, DefaultDepth(Dpy, DefaultScreen(Dpy)));
    PGc := XCreateGC(Dpy, Pm, 0, nil);
    XSetForeground(Dpy, PGc, StrToInt('$' + PixSpec));
    XFillRectangle(Dpy, Pm, PGc, 0, 0, 16, 16);
    FillChar(WmHints, SizeOf(WmHints), 0);
    WmHints.flags := IconPixmapHint;
    WmHints.icon_pixmap := Pm;
    XSetWMHints(Dpy, Win, @WmHints);
  end;
  if AskExtents then
  begin
    FillChar(Msg, SizeOf(Msg), 0);
    Msg._type := ClientMessage;
    Msg.xclient.window := Win;
    Msg.xclient.message_type := XInternAtom(Dpy, '_NET_REQUEST_FRAME_EXTENTS', 0);
    Msg.xclient.format := 32;
    XSendEvent(Dpy, DefaultRootWindow(Dpy), 0, SubstructureRedirectMask or SubstructureNotifyMask, @Msg);
    XSync(Dpy, 0);
    for ExtTry := 1 to 20 do
    begin
      ExtProp := nil;
      if (XGetWindowProperty(Dpy, Win, XInternAtom(Dpy, '_NET_FRAME_EXTENTS', 0), 0, 4, 0, XA_CARDINAL,
            @ExtType, @ExtFmt, @ExtN, @ExtAfter, @ExtProp) = 0) and (ExtProp <> nil) and (ExtN = 4) then
      begin
        Say(Format('requested extents=%d,%d,%d,%d', [PCULong(ExtProp)[0], PCULong(ExtProp)[1], PCULong(ExtProp)[2], PCULong(ExtProp)[3]]));
        XFree(ExtProp);
        Break;
      end;
      if ExtProp <> nil then XFree(ExtProp);
      Sleep(50);
    end;
  end;
  XSelectInput(Dpy, Win, StructureNotifyMask or ButtonPressMask or FocusChangeMask or ExposureMask or KeyPressMask);
  if UnmappedMode = '' then XMapWindow(Dpy, Win)
  else
  begin
    if UnmappedMode = 'iconic' then WmStateProp[0] := IconicState else WmStateProp[0] := WithdrawnState;
    WmStateProp[1] := 0;
    AWmState := XInternAtom(Dpy, 'WM_STATE', 0);
    XChangeProperty(Dpy, Win, AWmState, AWmState, 32, PropModeReplace, PByte(@WmStateProp[0]), 2);
  end;
  XFlush(Dpy);
  Say(Format('mapped id=0x%x', [Win]));
  T0 := FpTime;
  Changed := False;
  while True do
  begin
    Now_ := FpTime;
    if Now_ - T0 >= Secs then Break;
    if (NewTitle <> '') and (not Changed) and (Now_ - T0 >= ChangeAfter) then
    begin
      XStoreName(Dpy, Win, PChar(NewTitle));
      XFlush(Dpy);
      Changed := True;
      Say('title changed to ' + NewTitle);
    end;
    if (FsLater <> '') and (not FsSent) and (Now_ - T0 >= StrToInt(Field(FsLater, 4))) then
    begin
      FillChar(Msg, SizeOf(Msg), 0);
      Msg._type := ClientMessage;
      Msg.xclient.window := Win;
      Msg.xclient.message_type := XInternAtom(Dpy, '_NET_WM_FULLSCREEN_MONITORS', 0);
      Msg.xclient.format := 32;
      for K := 0 to 3 do Msg.xclient.data.l[K] := StrToInt(Field(FsLater, K));
      XSendEvent(Dpy, DefaultRootWindow(Dpy), 0, SubstructureRedirectMask or SubstructureNotifyMask, @Msg);
      XFlush(Dpy);
      FsSent := True;
      Say('fullscreen monitors asked');
    end;
    if (UrgentAfter >= 0) and (not UrgentDone) and (Now_ - T0 >= UrgentAfter) then
    begin
      FillChar(WmHints, SizeOf(WmHints), 0);
      WmHints.flags := XUrgencyHint;
      XSetWMHints(Dpy, Win, @WmHints);
      XFlush(Dpy);
      UrgentDone := True;
      Say('urgency set');
    end;
    if (IconLater <> '') and (not IconChanged) and (Now_ - T0 >= IconAfter) then
    begin
      SetIcons(Dpy, Win, IconLater + ':32');
      XFlush(Dpy);
      IconChanged := True;
      Say('icon changed');
    end;
    if (MotifLater <> '') and (not MotifChanged) and (Now_ - T0 >= MotifAfter) then
    begin
      SetMotif(Dpy, Win, MotifLater);
      XFlush(Dpy);
      MotifChanged := True;
      Say('motif hints changed to ' + MotifLater);
    end;
    if (IconifyAfter >= 0) and (not Iconified) and (Now_ - T0 >= IconifyAfter) then
    begin
      XIconifyWindow(Dpy, Win, DefaultScreen(Dpy));
      XFlush(Dpy);
      Iconified := True;
      Say('iconify requested');
    end;
    while XPending(Dpy) > 0 do
    begin
      XNextEvent(Dpy, @Ev);
      case Ev._type of
        ConfigureNotify:
          Say(Format('ConfigureNotify x=%d y=%d w=%d h=%d synthetic=%d',
            [Ev.xconfigure.x, Ev.xconfigure.y, Ev.xconfigure.width, Ev.xconfigure.height,
             Ord(Ev.xconfigure.send_event <> 0)]));
        ButtonPress:
        begin
          Say(Format('ButtonPress x=%d y=%d button=%d', [Ev.xbutton.x, Ev.xbutton.y, Ev.xbutton.button]));
          if MoveResizeDir >= 0 then
          begin
            XUngrabPointer(Dpy, CurrentTime);   { like GTK/Qt: release the implicit grab so the WM can take over }
            FillChar(Msg, SizeOf(Msg), 0);
            Msg._type := ClientMessage;
            Msg.xclient.window := Win;
            Msg.xclient.message_type := XInternAtom(Dpy, '_NET_WM_MOVERESIZE', 0);
            Msg.xclient.format := 32;
            Msg.xclient.data.l[0] := Ev.xbutton.x_root;
            Msg.xclient.data.l[1] := Ev.xbutton.y_root;
            Msg.xclient.data.l[2] := MoveResizeDir;
            Msg.xclient.data.l[3] := Ev.xbutton.button;
            Msg.xclient.data.l[4] := 1;
            XSendEvent(Dpy, DefaultRootWindow(Dpy), 0,
              SubstructureRedirectMask or SubstructureNotifyMask, @Msg);
            XFlush(Dpy);
            Say('sent _NET_WM_MOVERESIZE ' + IntToStr(MoveResizeDir));
          end;
        end;
        MapNotify: Say('MapNotify');
        UnmapNotify: Say('UnmapNotify');
        FocusIn: Say('FocusIn');
        FocusOut: Say('FocusOut');
        KeyPress: Say('KeyPress');
        ClientMessage:
          if (Ev.xclient.message_type = WmProtocols) and (TAtom(Ev.xclient.data.l[0]) = WmPing) then
          begin
            Say('ping');
            if not Hang then
            begin
              Ev.xclient.window := DefaultRootWindow(Dpy);
              XSendEvent(Dpy, DefaultRootWindow(Dpy), 0, SubstructureRedirectMask or SubstructureNotifyMask, @Ev);
              XFlush(Dpy);
            end;
          end
          else if (Ev.xclient.message_type = WmProtocols) and (TAtom(Ev.xclient.data.l[0]) = WmDelete) then
          begin
            Say('WM_DELETE_WINDOW');
            if not Hang then
            begin
              XDestroyWindow(Dpy, Win);
              XCloseDisplay(Dpy);
              Halt(0);
            end;
          end;
      end;
    end;
    Sleep(40);
  end;
  Say('timeout');
  XCloseDisplay(Dpy);
end.
