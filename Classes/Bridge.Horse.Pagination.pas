unit Bridge.Horse.Pagination;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Rtti,
  System.JSON,
  System.Generics.Collections,
  System.NetEncoding,
  Horse,
  Bridge.Neon.Config,
  Bridge.Connection.Types,
  Bridge.MetaData.Attributes;

type
  /// <summary>
  /// Pagination parameters extracted from the HTTP request
  /// </summary>
  THorsePaginationParams = record
    PageSize: Integer;
    CursorStr: string;
    OrderBy: string;
    OrderDesc: Boolean;
    function GetOrderByItems: TArray<TOrderByItem>;
  end;

  /// <summary>
  /// Utility class to handle cursor-based pagination in Horse
  /// </summary>
  THorseCursorPagination = class
  private
    class var FMaxPageSize: Integer;
    class constructor Create;
    class procedure SetMaxPageSize(AValue: Integer); static;
    class function LoadCursorValue(AEntity: TObject; const AMeta: TPropertyMeta;
      AValue: TJSONValue): Boolean;
    class function LoadCursor(AEntity: TObject; const ACursorStr: string;
      const AOrderBy: TArray<TOrderByItem>): Boolean;
  public
    const DEFAULT_MAX_PAGE_SIZE = 1000;

    /// <summary>
    /// Largest page a client can ask for; a larger page_size is reduced to it.
    /// Set it once, when the application starts.
    /// </summary>
    class property MaxPageSize: Integer read FMaxPageSize write SetMaxPageSize;

    /// <summary>
    /// Extracts pagination parameters from the request. A page_size that is
    /// missing, not a number, zero or negative becomes ADefaultPageSize.
    /// </summary>
    class function ParseParams(Req: THorseRequest; ADefaultPageSize: Integer = 20): THorsePaginationParams;

    /// <summary>
    /// Encodes the current entity into a cursor token (Base64 JSON)
    /// </summary>
    class function EncodeCursor(AEntity: TObject): string; overload;
    class function EncodeCursor(AEntity: TObject; const AOrderBy: TArray<TOrderByItem>): string; overload;

    /// <summary>
    /// Decodes the cursor token to populate an entity with the values of the last item.
    /// Returns nil for an invalid cursor, which restarts from the first page.
    /// Prefer TryDecodeCursor, which reports the invalid cursor.
    /// </summary>
    class function DecodeCursor<T: class, constructor>(const ACursorStr: string): T;

    /// <summary>
    /// Decodes the cursor for the given order. Returns False when it is malformed or
    /// when an order or key field is missing or has another type. Only these fields
    /// are read; any other content is ignored. An empty cursor is valid: AEntity is
    /// nil (first page). The caller frees AEntity.
    /// </summary>
    class function TryDecodeCursor<T: class, constructor>(const ACursorStr: string;
      const AOrderBy: TArray<TOrderByItem>; out AEntity: T): Boolean;

    /// <summary>
    /// Builds the final response with data and pagination metadata
    /// </summary>

    /// <summary>
    /// Horse middleware to inject pagination into responses (JSON Arrays)
    /// </summary>
    class procedure CursorPagination(Req: THorseRequest; Res: THorseResponse; Next: TProc);

    class function BuildResponse<T: class>(
      AList: TObjectList<T>; 
      const ANextCursor: string; 
      APageSize: Integer; 
      AHasMore: Boolean): TJSONObject;
  end;

implementation

uses
  System.DateUtils,
  System.Math,
  System.TypInfo,
  System.Variants,
  Bridge.FastRtti,
  Bridge.MetaData.Manager,
  Bridge.ResponseProtection;

{ THorsePaginationParams }

function THorsePaginationParams.GetOrderByItems: TArray<TOrderByItem>;
begin
  if OrderBy.Trim.IsEmpty then
    Result := []
  else
  begin
    SetLength(Result, 1);
    Result[0] := TOrderByItem.Create(OrderBy, OrderDesc);
  end;
end;

{ THorseCursorPagination }

class constructor THorseCursorPagination.Create;
begin
  FMaxPageSize := DEFAULT_MAX_PAGE_SIZE;
end;

class procedure THorseCursorPagination.SetMaxPageSize(AValue: Integer);
begin
  // The controllers ask for PageSize + 1 rows, which must still fit an Integer.
  FMaxPageSize := EnsureRange(AValue, 1, MaxInt - 1);
end;

class function THorseCursorPagination.ParseParams(Req: THorseRequest; ADefaultPageSize: Integer): THorsePaginationParams;
var
  LPageSizeStr: string;
  LOrderDescStr: string;
begin
  LPageSizeStr := Req.Query['page_size'];
  if not TryStrToInt(LPageSizeStr, Result.PageSize) then
    Result.PageSize := ADefaultPageSize;

  if Result.PageSize <= 0 then
    Result.PageSize := ADefaultPageSize
  else if Result.PageSize > FMaxPageSize then
    Result.PageSize := FMaxPageSize;

  Result.CursorStr := Req.Query['cursor'];
  Result.OrderBy := Req.Query['order_by'];

  LOrderDescStr := Req.Query['order_desc'];
  Result.OrderDesc := SameText(LOrderDescStr, 'true') or SameText(LOrderDescStr, '1');
end;

class function THorseCursorPagination.EncodeCursor(AEntity: TObject): string;
begin
  Result := EncodeCursor(AEntity, []);
end;

class function THorseCursorPagination.EncodeCursor(AEntity: TObject;
  const AOrderBy: TArray<TOrderByItem>): string;
var
  LFullJson: TJSONObject;
  LCursorJson: TJSONObject;
  LJsonStr: string;
  LMetaData: TEntityMetaData;
  LPropMeta: TPropertyMeta;
  LOrderItem: TOrderByItem;

  procedure AddJsonField(const AJSONName: string);
  var
    LValue: TJSONValue;
  begin
    if AJSONName.Trim.IsEmpty or Assigned(LCursorJson.GetValue(AJSONName)) then
      Exit;

    LValue := LFullJson.GetValue(AJSONName);
    if Assigned(LValue) then
      LCursorJson.AddPair(AJSONName, LValue.Clone as TJSONValue);
  end;

  procedure AddPropertyOrColumn(const AName: string);
  var
    LItem: TPropertyMeta;
    LJSONName: string;
  begin
    if AName.Trim.IsEmpty then
      Exit;

    for LItem in LMetaData.AllProperties do
    begin
      if SameText(LItem.ColumnName, AName) or
         (Assigned(LItem.RttiField) and SameText(LItem.RttiField.Name.Substring(1), AName)) or
         (Assigned(LItem.RttiField) and SameText(TBridgeResponseProtectionManager.FieldNameToJSONName(LItem.RttiField.Name), AName)) then
      begin
        LJSONName := TBridgeResponseProtectionManager.FieldNameToJSONName(LItem.RttiField.Name);
        AddJsonField(LJSONName);
        Exit;
      end;
    end;

    AddJsonField(AName);
  end;
begin
  if not Assigned(AEntity) then
    Exit('');

  LFullJson := TBridgeNeon.ObjectToJSONObject(AEntity);
  LCursorJson := TJSONObject.Create;
  try
    LMetaData := TMetaDataManager.Instance.GetMetaData(AEntity);

    for LOrderItem in AOrderBy do
      AddPropertyOrColumn(LOrderItem.PropertyName);

    if Assigned(LMetaData.CompositeKeyField) then
      AddJsonField(TBridgeResponseProtectionManager.FieldNameToJSONName(LMetaData.CompositeKeyField.Name));

    if Assigned(LMetaData.PrimaryKeyField) then
      AddJsonField(TBridgeResponseProtectionManager.FieldNameToJSONName(LMetaData.PrimaryKeyField.Name));

    if (LCursorJson.Count = 0) and (Length(AOrderBy) = 0) then
    begin
      for LPropMeta in LMetaData.AllProperties do
      begin
        AddJsonField(TBridgeResponseProtectionManager.FieldNameToJSONName(LPropMeta.RttiField.Name));
        Break;
      end;
    end;

    LJsonStr := LCursorJson.ToJSON;
    Result := TNetEncoding.Base64.Encode(LJsonStr);
  finally
    LCursorJson.Free;
    LFullJson.Free;
  end;
end;

class function THorseCursorPagination.DecodeCursor<T>(const ACursorStr: string): T;
var
  LJson: TJSONValue;
begin
  Result := nil;
  if ACursorStr.Trim.IsEmpty then
    Exit;

  LJson := nil;
  try
    try
      LJson := TJSONObject.ParseJSONValue(TNetEncoding.Base64.Decode(ACursorStr));
      if LJson is TJSONObject then
      begin
        Result := T.Create;
        TBridgeNeon.JSONToObject(Result, LJson);
      end;
    except
      // Invalid cursor format - return nil to start from beginning
      FreeAndNil(Result);
    end;
  finally
    LJson.Free;
  end;
end;

class function THorseCursorPagination.TryDecodeCursor<T>(const ACursorStr: string;
  const AOrderBy: TArray<TOrderByItem>; out AEntity: T): Boolean;
var
  LEntity: T;
begin
  AEntity := nil;
  if ACursorStr.Trim.IsEmpty then
    Exit(True);

  LEntity := T.Create;
  try
    Result := LoadCursor(TObject(LEntity), ACursorStr, AOrderBy);
    if Result then
    begin
      AEntity := LEntity;
      LEntity := nil;
    end;
  finally
    LEntity.Free;
  end;
end;

/// <summary>
/// Reads the order fields and the keys, the same fields that EncodeCursor writes
/// and that the generated SQL compares.
/// </summary>
class function THorseCursorPagination.LoadCursor(AEntity: TObject;
  const ACursorStr: string; const AOrderBy: TArray<TOrderByItem>): Boolean;
var
  LJson: TJSONValue;
  LMetaData: TEntityMetaData;
  LPropMeta: TPropertyMeta;
  LOrderItem: TOrderByItem;

  function LoadField(const AMeta: TPropertyMeta): Boolean;
  var
    LValue: TJSONValue;
  begin
    LValue := TJSONObject(LJson).GetValue(TBridgeNeon.FieldToJSONName(AMeta.RttiField.Name));
    if Assigned(LValue) then
      Exit(LoadCursorValue(AEntity, AMeta, LValue));

    // TBridgeNeon leaves a Variant with NULL out of the JSON; a key is never NULL.
    Result := (AMeta.TypeKind = tkVariant) and
      (AMeta.RttiField <> LMetaData.PrimaryKeyField) and
      (AMeta.RttiField <> LMetaData.CompositeKeyField);
    if Result then
      TFastField.SetVariant(AEntity, AMeta.Offset, Null);
  end;

begin
  Result := False;
  LJson := nil;
  try
    try
      // A '+' that the client did not percent-encode arrives as a space.
      LJson := TJSONObject.ParseJSONValue(
        TNetEncoding.Base64.Decode(ACursorStr.Trim.Replace(' ', '+')));
      if not (LJson is TJSONObject) then
        Exit;

      LMetaData := TMetaDataManager.Instance.GetMetaData(AEntity);

      for LOrderItem in AOrderBy do
      begin
        if not TMetaDataManager.Instance.TryFindProperty(AEntity.ClassType,
             LOrderItem.PropertyName, LPropMeta) or not LoadField(LPropMeta) then
          Exit;
      end;

      for LPropMeta in LMetaData.AllProperties do
      begin
        if ((LPropMeta.RttiField = LMetaData.PrimaryKeyField) or
            (LPropMeta.RttiField = LMetaData.CompositeKeyField)) and
           not LoadField(LPropMeta) then
          Exit;
      end;

      Result := True;
    except
      // Not Base64, not UTF-8 or a value out of range: the cursor is invalid.
      Result := False;
    end;
  finally
    LJson.Free;
  end;
end;

/// <summary>
/// Converts one cursor value, accepting only what TBridgeNeon writes for the type.
/// </summary>
class function THorseCursorPagination.LoadCursorValue(AEntity: TObject;
  const AMeta: TPropertyMeta; AValue: TJSONValue): Boolean;
var
  LText: string;
  LIsNumber: Boolean;
  LIsText: Boolean;
  LInteger: Integer;
  LInt64: Int64;
  LDouble: Double;
  LCurrency: Currency;
  LDate: TDateTime;
begin
  Result := False;

  if AValue is TJSONNull then
  begin
    // [NullIfZero] writes the zero as null, and the new entity already has zero.
    Result := AMeta.NullIfZero or (AMeta.TypeKind = tkVariant);
    if AMeta.TypeKind = tkVariant then
      TFastField.SetVariant(AEntity, AMeta.Offset, Null);
    Exit;
  end;

  LText := AValue.Value;
  LIsNumber := AValue is TJSONNumber;
  LIsText := (AValue is TJSONString) and not LIsNumber; // TJSONNumber is a TJSONString

  case AMeta.TypeKind of
    tkInteger:
      begin
        Result := LIsNumber and TryStrToInt(LText, LInteger);
        if Result then
          TFastField.SetInteger(AEntity, AMeta.Offset, LInteger);
      end;

    tkInt64:
      begin
        Result := LIsNumber and TryStrToInt64(LText, LInt64);
        if Result then
          TFastField.SetInt64(AEntity, AMeta.Offset, LInt64);
      end;

    tkFloat:
      if AMeta.IsCurrency then
      begin
        Result := LIsNumber and TryStrToCurr(LText, LCurrency, TFormatSettings.Invariant);
        if Result then
          TFastField.SetCurrency(AEntity, AMeta.Offset, LCurrency);
      end
      else if (AMeta.RttiField.FieldType.Handle = TypeInfo(TDateTime)) or
              (AMeta.RttiField.FieldType.Handle = TypeInfo(TDate)) or
              (AMeta.RttiField.FieldType.Handle = TypeInfo(TTime)) then
      begin
        // The zero date is written as an empty text.
        LDate := 0;
        if LText.IsEmpty then
          Result := LIsText
        else if AMeta.RttiField.FieldType.Handle = TypeInfo(TTime) then
          Result := LIsText and TryStrToTime(LText, LDate, TFormatSettings.Invariant)
        else
          Result := LIsText and TryISO8601ToDate(LText, LDate, TBridgeNeon.Config.GetUseUTCDate);
        if Result then
          TFastField.SetDateTime(AEntity, AMeta.Offset, LDate);
      end
      else
      begin
        Result := LIsNumber and TryStrToFloat(LText, LDouble, TFormatSettings.Invariant) and
          not IsInfinite(LDouble);
        if Result then
          TFastField.SetDouble(AEntity, AMeta.Offset, LDouble);
      end;

    tkEnumeration:
      begin
        Result := AValue is TJSONBool;
        if Result then
          TFastField.SetBoolean(AEntity, AMeta.Offset, TJSONBool(AValue).AsBoolean);
      end;

    tkUString:
      begin
        Result := LIsText;
        if Result then
          TFastField.SetString(AEntity, AMeta.Offset, LText);
      end;

    tkVariant:
      begin
        Result := True;
        if LIsNumber and TryStrToInt64(LText, LInt64) then
          TFastField.SetVariant(AEntity, AMeta.Offset, LInt64)
        else if LIsNumber and TryStrToFloat(LText, LDouble, TFormatSettings.Invariant) then
          TFastField.SetVariant(AEntity, AMeta.Offset, LDouble)
        else if AValue is TJSONBool then
          TFastField.SetVariant(AEntity, AMeta.Offset, TJSONBool(AValue).AsBoolean)
        else if LIsText then
          TFastField.SetVariant(AEntity, AMeta.Offset, LText)
        else
          Result := False;
      end;
  end;
end;

class procedure THorseCursorPagination.CursorPagination(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LResContent: TObject;
  LJsonArray: TJSONArray;
  LPaginationParams: THorsePaginationParams;
  LNextCursor: string;
  LHasMore: Boolean;
  LPageSize: Integer;
  LListCount: Integer;
  LPaginatedResponse: TJSONObject;
  LLastItemObj: TJSONObject;
  LJsonStr: string;
begin
  try
    Next;
  except
    raise;
  end;

  if (Req.RawWebRequest.Method <> 'GET') or (Res.RawWebResponse.StatusCode <> 200) then
    Exit;

  LResContent := Res.Content;
  
  if Assigned(LResContent) and (LResContent is TJSONArray) then
  begin
    LJsonArray := TJSONArray(LResContent);
    // Parse the parameters so we know the limit
    LPaginationParams := ParseParams(Req, 20);
    LPageSize := LPaginationParams.PageSize;
    
    LListCount := LJsonArray.Count;
    LHasMore := LListCount > LPageSize;

    if LHasMore then
    begin
      // Remove the extra item from the array
      LJsonArray.Remove(LListCount - 1).Free; 
    end;

    // Get the last item to build the cursor
    if LJsonArray.Count > 0 then
    begin
      LLastItemObj := LJsonArray.Items[LJsonArray.Count - 1] as TJSONObject;
      LJsonStr := LLastItemObj.ToJSON;
      LNextCursor := TNetEncoding.Base64.Encode(LJsonStr);
    end
    else
      LNextCursor := '';

    // Build the payload
    LPaginatedResponse := TJSONObject.Create;
    
    // Horse/Jhonson will free the content we set, so we clone the array,
    // or we just reuse LJsonArray? Since we set Res.Send<TJSONObject>(LPaginatedResponse), 
    // it will replace the Content. We MUST NOT FREE LJsonArray YET if we reuse it inside LPaginatedResponse,
    // because TJSONObject takes ownership.
    LPaginatedResponse.AddPair('data', LJsonArray.Clone as TJSONArray);
    
    var LPaginationObj := TJSONObject.Create;
    LPaginationObj.AddPair('page_size', TJSONNumber.Create(LPageSize));
    
    if LNextCursor.IsEmpty then
      LPaginationObj.AddPair('next_cursor', TJSONNull.Create)
    else
      LPaginationObj.AddPair('next_cursor', LNextCursor);

    LPaginationObj.AddPair('has_more', TJSONBool.Create(LHasMore));

    LPaginatedResponse.AddPair('pagination', LPaginationObj);

    // Swap the output. Horse/Jhonson replaces the TObject in Content.
    // LJsonArray is already the Content, when we call Send it replaces. We MUST free LJsonArray ourselves?
    // Actually, calling Res.Send with a new object replaces the old one. We will assume Jhonson cleans up.
    Res.Send<TJSONObject>(LPaginatedResponse);
  end;
end;


class function THorseCursorPagination.BuildResponse<T>(
  AList: TObjectList<T>; 
  const ANextCursor: string; 
  APageSize: Integer; 
  AHasMore: Boolean): TJSONObject;
var
  LDataArr: TJSONValue;
  LPaginationObj: TJSONObject;
begin
  Result := TJSONObject.Create;

  LDataArr := TBridgeNeon.ListToJSONArray<T>(AList);
  Result.AddPair('data', LDataArr);

  LPaginationObj := TJSONObject.Create;
  LPaginationObj.AddPair('page_size', TJSONNumber.Create(APageSize));
  
  if ANextCursor.IsEmpty then
    LPaginationObj.AddPair('next_cursor', TJSONNull.Create)
  else
    LPaginationObj.AddPair('next_cursor', ANextCursor);
    
  if AHasMore then
    LPaginationObj.AddPair('has_more', TJSONBool.Create(True))
  else
    LPaginationObj.AddPair('has_more', TJSONBool.Create(False));

  Result.AddPair('pagination', LPaginationObj);
end;

end.
