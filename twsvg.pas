unit twsvg;

{ SVG icons through librsvg and cairo, loaded at run time so neither is a dependency: without
  them an application that ships only SVG keeps the generic glyph. }

{$mode objfpc}{$H+}

interface

uses
  twimage;

function HaveSvg: Boolean;
{ renders the file into a Size x Size image (aspect ratio kept), nil if it cannot }
function RenderSvg(const FileName: string; Size: Integer): TImg;

implementation

uses
  SysUtils, Math, ctypes, dynlibs;

type
  TRsvgRectangle = record
    x, y, width, height: Double;
  end;
  PRsvgRectangle = ^TRsvgRectangle;      { C takes a pointer: a cdecl const record would go by value }

var
  Tried: Boolean = False;
  rsvg_new: function(FileName: PAnsiChar; Error: Pointer): Pointer; cdecl = nil;
  rsvg_render: function(Handle, Cr: Pointer; Viewport: PRsvgRectangle; Error: Pointer): cint; cdecl = nil;
  surf_create: function(Format, W, H: cint): Pointer; cdecl = nil;
  surf_destroy: procedure(S: Pointer); cdecl = nil;
  surf_flush: procedure(S: Pointer); cdecl = nil;
  surf_data: function(S: Pointer): PByte; cdecl = nil;
  surf_stride: function(S: Pointer): cint; cdecl = nil;
  cr_create: function(S: Pointer): Pointer; cdecl = nil;
  cr_destroy: procedure(Cr: Pointer); cdecl = nil;
  obj_unref: procedure(O: Pointer); cdecl = nil;

function HaveSvg: Boolean;
var
  R, C, G: TLibHandle;
begin
  if not Tried then
  begin
    Tried := True;
    R := LoadLibrary('librsvg-2.so.2');
    C := LoadLibrary('libcairo.so.2');
    G := LoadLibrary('libgobject-2.0.so.0');
    if (R <> NilHandle) and (C <> NilHandle) and (G <> NilHandle) then
    begin
      Pointer(rsvg_new) := GetProcedureAddress(R, 'rsvg_handle_new_from_file');
      Pointer(rsvg_render) := GetProcedureAddress(R, 'rsvg_handle_render_document');
      Pointer(surf_create) := GetProcedureAddress(C, 'cairo_image_surface_create');
      Pointer(surf_destroy) := GetProcedureAddress(C, 'cairo_surface_destroy');
      Pointer(surf_flush) := GetProcedureAddress(C, 'cairo_surface_flush');
      Pointer(surf_data) := GetProcedureAddress(C, 'cairo_image_surface_get_data');
      Pointer(surf_stride) := GetProcedureAddress(C, 'cairo_image_surface_get_stride');
      Pointer(cr_create) := GetProcedureAddress(C, 'cairo_create');
      Pointer(cr_destroy) := GetProcedureAddress(C, 'cairo_destroy');
      Pointer(obj_unref) := GetProcedureAddress(G, 'g_object_unref');
    end;
  end;
  Result := Assigned(rsvg_new) and Assigned(rsvg_render) and Assigned(surf_create) and Assigned(surf_destroy) and
    Assigned(surf_flush) and Assigned(surf_data) and Assigned(surf_stride) and Assigned(cr_create) and
    Assigned(cr_destroy) and Assigned(obj_unref);
end;

function RenderSvg(const FileName: string; Size: Integer): TImg;
var
  Handle, Surf, Cr: Pointer;
  View: TRsvgRectangle;
  Data: PByte;
  Row: PLongWord;
  X, Y, Stride: Integer;
  P, A: LongWord;
  Mask: TFPUExceptionMask;
begin
  Result := nil;
  if (Size < 1) or not HaveSvg then Exit;
  { C libraries divide by zero and the like on purpose; FPC would raise }
  Mask := SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow, exUnderflow, exPrecision]);
  try
    Handle := rsvg_new(PAnsiChar(FileName), nil);
    if Handle = nil then Exit;
    Surf := surf_create(0 { ARGB32 }, Size, Size);
    Cr := cr_create(Surf);
    View.x := 0; View.y := 0; View.width := Size; View.height := Size;
    if rsvg_render(Handle, Cr, @View, nil) <> 0 then
    begin
      surf_flush(Surf);
      Data := surf_data(Surf);
      Stride := surf_stride(Surf);
      if Data <> nil then
      begin
        Result := TImg.Create(Size, Size);
        for Y := 0 to Size - 1 do
        begin
          Row := PLongWord(Data + Y * Stride);
          for X := 0 to Size - 1 do
          begin
            P := Row[X];
            A := P shr 24;
            { cairo premultiplies; TImg does not }
            if (A > 0) and (A < 255) then
              P := (A shl 24) or (Min(255, ((P shr 16) and 255) * 255 div A) shl 16) or
                (Min(255, ((P shr 8) and 255) * 255 div A) shl 8) or Min(255, (P and 255) * 255 div A);
            Result.SetPx(X, Y, P);
          end;
        end;
      end;
    end;
    cr_destroy(Cr);
    surf_destroy(Surf);
    obj_unref(Handle);
  finally
    ClearExceptions(False);
    SetExceptionMask(Mask);
  end;
end;

end.
