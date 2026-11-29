unit twicons;

{ An icon for a window that sets no _NET_WM_ICON: the pixmap in its WM_HINTS, else the icon of the
  installed application its WM_CLASS names (.desktop file, hicolor, pixmaps): PNG, XPM, and SVG
  where librsvg is installed. }

{$mode objfpc}{$H+}

interface

uses
  ctypes, x, xlib, xutil, twimage;

{ the WM_HINTS icon_pixmap (with its mask), or nil }
function WmHintsIcon(Dpy: PDisplay; Win: TWindow): TImg;
{ the file of the application's icon, preferring Size pixels or a little larger; '' if none is found }
function AppIconFile(const Instance, ClassName: string; Size: Integer): string;
{ loads a .png, .xpm or .svg (rendered at Size), nil if it cannot be read }
function LoadIconFile(const FileName: string; Size: Integer): TImg;

implementation

uses
  SysUtils, Classes, twsvg;

function XDestroyImageFn(Image: PXImage): cint; cdecl; external 'X11' name 'XDestroyImage';

function WmHintsIcon(Dpy: PDisplay; Win: TWindow): TImg;
var
  H: PXWMHints;
  Pm, Mask: TPixmap;
  Root: TWindow;
  X, Y: cint;
  W, Ht, Border, Depth, MW, MH, MDepth: cuint;
  Img, MImg: PXImage;
  PX, PY: Integer;
  P: culong;
  C: LongWord;
begin
  Result := nil;
  H := XGetWMHints(Dpy, Win);
  if H = nil then Exit;
  Pm := 0; Mask := 0;
  if (H^.flags and IconPixmapHint) <> 0 then Pm := H^.icon_pixmap;
  if (H^.flags and IconMaskHint) <> 0 then Mask := H^.icon_mask;
  XFree(H);
  if Pm = 0 then Exit;
  if XGetGeometry(Dpy, Pm, @Root, @X, @Y, @W, @Ht, @Border, @Depth) = 0 then Exit;
  if (W = 0) or (Ht = 0) or (W > 256) or (Ht > 256) or not ((Depth = 1) or (Depth >= 24)) then Exit;
  Img := XGetImage(Dpy, Pm, 0, 0, W, Ht, culong(-1), ZPixmap);
  if Img = nil then Exit;
  MImg := nil;
  if (Mask <> 0) and (XGetGeometry(Dpy, Mask, @Root, @X, @Y, @MW, @MH, @Border, @MDepth) <> 0) and
     (MDepth = 1) and (MW >= W) and (MH >= Ht) then
    MImg := XGetImage(Dpy, Mask, 0, 0, W, Ht, culong(-1), ZPixmap);
  Result := TImg.Create(W, Ht);
  for PY := 0 to Integer(Ht) - 1 do
    for PX := 0 to Integer(W) - 1 do
    begin
      P := XGetPixel(Img, PX, PY);
      if Depth = 1 then
      begin
        if P <> 0 then C := $FF000000 else C := $FFFFFFFF;
      end
      else
        C := $FF000000 or LongWord(P and $FFFFFF);
      if (MImg <> nil) and (XGetPixel(MImg, PX, PY) = 0) then C := 0;
      Result.SetPx(PX, PY, C);
    end;
  if MImg <> nil then XDestroyImageFn(MImg);
  XDestroyImageFn(Img);
end;

{ XDG data directories, the user's first }
procedure DataDirs(L: TStringList);
var
  S, Rest: string;
  P: Integer;
begin
  S := GetEnvironmentVariable('XDG_DATA_HOME');
  if S = '' then S := GetEnvironmentVariable('HOME') + '/.local/share';
  L.Add(S);
  Rest := GetEnvironmentVariable('XDG_DATA_DIRS');
  if Rest = '' then Rest := '/usr/local/share:/usr/share';
  while Rest <> '' do
  begin
    P := Pos(':', Rest);
    if P = 0 then P := Length(Rest) + 1;
    if P > 1 then L.Add(Copy(Rest, 1, P - 1));
    Delete(Rest, 1, P);
  end;
end;

{ Icon= and StartupWMClass= of the [Desktop Entry] group }
procedure ReadDesktop(const FileName: string; out Icon, WmClass: string);
var
  F: TextFile;
  Line: string;
  InMain: Boolean;
begin
  Icon := ''; WmClass := '';
  AssignFile(F, FileName);
  {$I-}
  Reset(F);
  {$I+}
  if IOResult <> 0 then Exit;
  InMain := False;
  while not Eof(F) do
  begin
    ReadLn(F, Line);
    if (Line <> '') and (Line[1] = '[') then InMain := Line = '[Desktop Entry]'
    else if InMain then
    begin
      if Copy(Line, 1, 5) = 'Icon=' then Icon := Trim(Copy(Line, 6, MaxInt))
      else if Copy(Line, 1, 15) = 'StartupWMClass=' then WmClass := Trim(Copy(Line, 16, MaxInt));
    end;
  end;
  CloseFile(F);
end;

{ Icon= of the .desktop file that belongs to this WM_CLASS: StartupWMClass says so outright, else the
  file is named after it (also as the last part of a reverse-domain name) }
function DesktopIcon(Dirs: TStringList; const Instance, ClassName: string): string;
var
  I: Integer;
  R: TSearchRec;
  Icon, WmClass, Base, Inst, Cls: string;
  ByName: string;

  function Named(const N: string): Boolean;
  begin
    Result := (N <> '') and ((Base = N) or ((Length(Base) > Length(N)) and
      (Copy(Base, Length(Base) - Length(N), MaxInt) = '.' + N)));
  end;

begin
  Result := '';
  ByName := '';
  Inst := LowerCase(Instance);
  Cls := LowerCase(ClassName);
  for I := 0 to Dirs.Count - 1 do
    if FindFirst(Dirs[I] + '/applications/*.desktop', faAnyFile, R) = 0 then
    begin
      repeat
        ReadDesktop(Dirs[I] + '/applications/' + R.Name, Icon, WmClass);
        if Icon = '' then Continue;
        if (WmClass <> '') and (SameText(WmClass, Instance) or SameText(WmClass, ClassName)) then
        begin
          FindClose(R);
          Exit(Icon);
        end;
        Base := LowerCase(Copy(R.Name, 1, Length(R.Name) - Length('.desktop')));
        if (ByName = '') and (Named(Inst) or Named(Cls)) then ByName := Icon;
      until FindNext(R) <> 0;
      FindClose(R);
    end;
  Result := ByName;
end;

function ThemedFile(Dirs: TStringList; const Name: string; Size: Integer): string;
const
  Sizes: array[0..10] of Integer = (16, 22, 24, 32, 48, 64, 72, 96, 128, 256, 512);

  function Try_(const Path: string): Boolean;
  begin
    Result := FileExists(Path);
    if Result then ThemedFile := Path;
  end;

  function InSize(S: Integer): Boolean;
  var
    I: Integer;
  begin
    for I := 0 to Dirs.Count - 1 do
      if Try_(Format('%s/icons/hicolor/%dx%d/apps/%s.png', [Dirs[I], S, S, Name])) then Exit(True);
    Result := False;
  end;

var
  I: Integer;
begin
  Result := '';
  { the first size that is big enough, else the biggest smaller one }
  for I := 0 to High(Sizes) do
    if (Sizes[I] >= Size) and InSize(Sizes[I]) then Exit;
  { a vector icon beats stretching a small bitmap }
  if HaveSvg then
    for I := 0 to Dirs.Count - 1 do
      if Try_(Dirs[I] + '/icons/hicolor/scalable/apps/' + Name + '.svg') then Exit;
  for I := High(Sizes) downto 0 do
    if (Sizes[I] < Size) and InSize(Sizes[I]) then Exit;
  for I := 0 to Dirs.Count - 1 do
    if Try_(Dirs[I] + '/pixmaps/' + Name + '.png') or Try_(Dirs[I] + '/pixmaps/' + Name + '.xpm') or
       (HaveSvg and Try_(Dirs[I] + '/pixmaps/' + Name + '.svg')) then Exit;
end;

var
  Cache: TStringList = nil;      { "instance/class/size=file", so each application is looked up once }

function AppIconFile(const Instance, ClassName: string; Size: Integer): string;
var
  Dirs: TStringList;
  Key, Icon, Ext: string;
  I: Integer;
  Names: array[0..3] of string;
begin
  Result := '';
  if (Instance = '') and (ClassName = '') then Exit;
  if Cache = nil then Cache := TStringList.Create;
  Key := Instance + '/' + ClassName + '/' + IntToStr(Size);
  I := Cache.IndexOfName(Key);
  if I >= 0 then Exit(Cache.ValueFromIndex[I]);
  Dirs := TStringList.Create;
  try
    DataDirs(Dirs);
    Icon := DesktopIcon(Dirs, Instance, ClassName);
    Ext := LowerCase(ExtractFileExt(Icon));
    if (Icon <> '') and (Icon[1] = '/') then
    begin
      if ((Ext = '.png') or (Ext = '.xpm') or ((Ext = '.svg') and HaveSvg)) and FileExists(Icon) then Result := Icon;
      Icon := '';
    end
    else if (Ext = '.png') or (Ext = '.xpm') or (Ext = '.svg') then
      Icon := Copy(Icon, 1, Length(Icon) - 4);
    Names[0] := Icon; Names[1] := Instance; Names[2] := LowerCase(ClassName); Names[3] := LowerCase(Instance);
    for I := 0 to High(Names) do
    begin
      if Result <> '' then Break;
      { a name from a window must not walk out of the icon directories }
      if (Names[I] <> '') and (Pos('/', Names[I]) = 0) then Result := ThemedFile(Dirs, Names[I], Size);
    end;
  finally
    Dirs.Free;
  end;
  Cache.Add(Key + '=' + Result);
end;

function LoadIconFile(const FileName: string; Size: Integer): TImg;
begin
  Result := nil;
  try
    if LowerCase(ExtractFileExt(FileName)) = '.svg' then Result := RenderSvg(FileName, Size)
    else if LowerCase(ExtractFileExt(FileName)) = '.png' then Result := LoadPNGImg(FileName)
    else Result := LoadXPMImg(FileName, nil);
  except
    FreeAndNil(Result);
  end;
  if (Result <> nil) and ((Result.W < 1) or (Result.H < 1) or (Result.W > 1024) or (Result.H > 1024)) then
    FreeAndNil(Result);
end;

finalization
  Cache.Free;
end.
