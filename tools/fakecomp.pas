program fakecomp;

{ Test helper: just enough of a compositing manager for Alt+Tab thumbnails on a scratch display.
  Owns _NET_WM_CM_S0 and redirects the root's children with automatic updates (the server keeps
  painting the screen itself). Usage: fakecomp [seconds] }

{$mode objfpc}{$H+}

uses
  SysUtils, ctypes, x, xlib, twxcomposite;

var
  Dpy: PDisplay;
  Win: TWindow;
begin
  Dpy := XOpenDisplay(nil);
  if (Dpy = nil) or not LoadComposite then Halt(1);
  Win := XCreateSimpleWindow(Dpy, DefaultRootWindow(Dpy), -10, -10, 1, 1, 0, 0, 0);
  XSetSelectionOwner(Dpy, XInternAtom(Dpy, '_NET_WM_CM_S0', 0), Win, CurrentTime);
  XCompositeRedirectSubwindows(Dpy, DefaultRootWindow(Dpy), CompositeRedirectAutomatic);
  XSync(Dpy, 0);
  Sleep(StrToIntDef(ParamStr(1), 60) * 1000);
  XCloseDisplay(Dpy);
end.
