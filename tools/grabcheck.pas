program grabcheck;

{ Test helper: "held" if another client (the WM) has a passive grab on button 1 of the window,
  "free" if not. Usage: grabcheck 0xWINDOW [alt] }

{$mode objfpc}{$H+}

uses
  SysUtils, ctypes, x, xlib;

var
  Dpy: PDisplay;
  Win: TWindow;
  Mods: cuint;
  Failed: Boolean = False;

function OnError(D: PDisplay; E: PXErrorEvent): cint; cdecl;
begin
  Failed := True;
  Result := 0;
end;

begin
  Dpy := XOpenDisplay(nil);
  if Dpy = nil then Halt(2);
  Win := TWindow(StrToQWord(ParamStr(1)));
  if ParamStr(2) = 'alt' then Mods := Mod1Mask else Mods := 0;
  XSetErrorHandler(@OnError);
  XGrabButton(Dpy, 1, Mods, Win, 0, ButtonPressMask, GrabModeAsync, GrabModeAsync, None, None);
  XSync(Dpy, 0);
  if Failed then WriteLn('held')
  else
  begin
    WriteLn('free');
    XUngrabButton(Dpy, 1, Mods, Win);
  end;
  XCloseDisplay(Dpy);
end.
