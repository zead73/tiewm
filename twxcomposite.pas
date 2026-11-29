unit twxcomposite;

{ The little of libXcomposite tiewm needs, loaded at run time so it is not a dependency: without
  the library (or without a compositor) Alt+Tab simply shows its list. }

{$mode objfpc}{$H+}

interface

uses
  ctypes, x, xlib;

const
  CompositeRedirectAutomatic = 0;

type
  TNameWindowPixmap = function(dpy: PDisplay; w: TWindow): TPixmap; cdecl;
  TRedirectSubwindows = procedure(dpy: PDisplay; w: TWindow; update: cint); cdecl;

var
  XCompositeNameWindowPixmap: TNameWindowPixmap = nil;
  XCompositeRedirectSubwindows: TRedirectSubwindows = nil;

{ True if the library is there and its functions were found }
function LoadComposite: Boolean;

implementation

uses
  dynlibs;

var
  Lib: TLibHandle = NilHandle;
  Tried: Boolean = False;

function LoadComposite: Boolean;
begin
  if not Tried then
  begin
    Tried := True;
    Lib := LoadLibrary('libXcomposite.so.1');
    if Lib <> NilHandle then
    begin
      Pointer(XCompositeNameWindowPixmap) := GetProcedureAddress(Lib, 'XCompositeNameWindowPixmap');
      Pointer(XCompositeRedirectSubwindows) := GetProcedureAddress(Lib, 'XCompositeRedirectSubwindows');
    end;
  end;
  Result := Assigned(XCompositeNameWindowPixmap) and Assigned(XCompositeRedirectSubwindows);
end;

end.
