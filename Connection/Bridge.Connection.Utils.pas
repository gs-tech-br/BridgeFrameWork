unit Bridge.Connection.Utils;

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  System.StrUtils,
  System.Variants,
  System.Rtti,
  System.TypInfo,
  System.Classes,
  Data.DB,
  FireDAC.Comp.Client,
  FireDAC.Stan.Param,
  Bridge.Connection.Types,
  Bridge.MetaData.Manager,
  Bridge.MetaData.Attributes,
  Bridge.MetaData.Mapper,
  Bridge.FastRtti,
  Bridge.Connection.Log.Manager;



  function GetComparisonOperator(const AOperator: TComparisonOperator): string;
  function GetLogicOperator(const AOperator: TLogicOperator): string;
  function FormatValue(const AValue: Variant; const AOperator: TComparisonOperator): string;

  /// <summary>
  /// Gives the values to the parameters of the query. Every command except the batches binds
  /// here: texts as Unicode and, in PostgreSQL, Currency as NUMERIC.
  /// </summary>
  procedure BindParams(AQuery: TFDQuery; const AParams: TParamValues);

  /// <summary>
  /// Writes an IN criterion with one parameter per value (AParamName_1, AParamName_2...).
  /// The value is a Variant array, a single value or a text separated by commas. In the
  /// text, 'single quotes' keep commas and spaces, and '' inside them is one quote; blank
  /// items are skipped. Nulls are skipped too, and without any value the condition is
  /// 1 = 0, which no row meets.
  /// Texts are converted to the type of the column when AClass maps it. For any other
  /// column an unquoted number is a number and everything else is text.
  /// </summary>
  /// <param name="AClass">Entity of the query, or nil when only the table is known</param>
  /// <param name="AParams">Parameters to bind, in the order of the SQL</param>
  function BuildInCondition(const ACriterion: TCriterion; const AParamName: string;
    AClass: TClass; out AParams: TParamValues): string;

type
  /// <summary>
  /// Helper class for batch insert operations using prepared statements.
  /// Centralizes the InsertBatch logic for all database connectors.
  /// </summary>
  TBatchOperationHelper = class
  public
    class procedure Insert(
      AConnection: TFDConnection;
      const AList: TObject;
      AClassType: TClass;
      AGetColumns: TFunc<string, TStringList>;
      AQuoteIdentifier: TFunc<string, string> = nil);

    class procedure Update(
      AConnection: TFDConnection;
      const AList: TObject;
      AClassType: TClass;
      AGetColumns: TFunc<string, TStringList>;
      AQuoteIdentifier: TFunc<string, string> = nil);

    class procedure Delete(
      AConnection: TFDConnection;
      const AList: TObject;
      AClassType: TClass;
      AQuoteIdentifier: TFunc<string, string> = nil);
  end;

implementation

uses
  System.DateUtils;

/// <summary>
/// FireDAC sends Currency to PostgreSQL as MONEY: it has two decimals and no comparison
/// with NUMERIC.
/// </summary>
function CurrencyIsMoney(AConnection: TFDCustomConnection): Boolean;
begin
  Result := Assigned(AConnection) and SameText(AConnection.DriverName, 'PG');
end;

procedure BindParams(AQuery: TFDQuery; const AParams: TParamValues);
var
  LParam: TParamValue;
  LFDParam: TFDParam;
begin
  for LParam in AParams do
  begin
    LFDParam := AQuery.ParamByName(LParam.Name);

    // Preserve nulls before assigning a typed value. VarToStr(Null) would
    // otherwise turn a database NULL into an empty string.
    if VarIsNull(LParam.Value) or VarIsEmpty(LParam.Value) then
      LFDParam.Value := LParam.Value
    // Bind all Delphi string kinds as Unicode. Letting FireDAC infer this from
    // a Variant may choose an ANSI parameter, losing what is not in the code page.
    // The criteria do not inform the kind: tkUnknown.
    else if (LParam.TypeKind in [tkString, tkLString, tkWString, tkUString]) or
       ((LParam.TypeKind = tkUnknown) and VarIsStr(LParam.Value)) then
      LFDParam.AsWideString := VarToStr(LParam.Value)
    // Para TDateTime (varDate), usar AsDateTime evita ambiguidade com varDouble.
    else if VarType(LParam.Value) = varDate then
      LFDParam.AsDateTime := VarToDateTime(LParam.Value)
    else if (VarType(LParam.Value) = varCurrency) and CurrencyIsMoney(AQuery.Connection) then
      LFDParam.AsBCD := LParam.Value
    else
      LFDParam.Value := LParam.Value;
  end;
end;

/// <summary>
/// Parameter type of a property in a batch. That of a Variant is taken from the first
/// non-null row, and is ftUnknown when every row is null: the caller writes NULL as a
/// literal, since FireDAC rejects an array parameter whose data type it cannot infer.
/// Texts and Currency follow BindParams. Other property types keep ftUnknown and let
/// FireDAC infer it as before.
/// </summary>
function BatchParamDataType(AConnection: TFDCustomConnection; AList: TList<TObject>;
  const APropMeta: TPropertyMeta): TFieldType;
var
  LObject: TObject;
  LValue: Variant;
begin
  // [NullIfZero] rows may hold NULL, so the type cannot be left to inference.
  if APropMeta.NullIfZero then
    if APropMeta.TypeKind = tkInt64 then
      Exit(ftLargeint)
    else
      Exit(ftInteger);

  if APropMeta.TypeKind in [tkString, tkLString, tkWString, tkUString] then
    Exit(ftWideString);

  Result := ftUnknown;
  if APropMeta.TypeKind <> tkVariant then
  begin
    if (APropMeta.TypeKind = tkFloat) and CurrencyIsMoney(AConnection) and
       (VarType(TDataMapper.ColumnValue(AList[0], APropMeta)) = varCurrency) then
      Result := ftBCD;
    Exit;
  end;

  for LObject in AList do
  begin
    LValue := TFastField.GetVariant(LObject, APropMeta.Offset);
    if VarIsNull(LValue) or VarIsEmpty(LValue) then
      Continue;
    if VarIsStr(LValue) then
      Exit(ftWideString);
    if (VarType(LValue) = varCurrency) and CurrencyIsMoney(AConnection) then
      Exit(ftBCD);
    Exit(VarTypeToDataType(VarType(LValue)));
  end;
end;

/// <summary>
/// WHERE of a batch update or delete: the primary key and, with [CompositeKey], also
/// the company, as in the commands of a single row.
/// </summary>
function BatchKeyCondition(const AMetaData: TEntityMetaData;
  const AQuoteIdentifier: TFunc<string, string>): string;
begin
  Result := AQuoteIdentifier(AMetaData.PrimaryKeyColumn) + ' = :PID';
  if Assigned(AMetaData.CompositeKeyField) then
    Result := Result + ' AND ' + AQuoteIdentifier(AMetaData.CompositeKeyColumn) + ' = :PCOMPANY';
end;

/// <summary>
/// Fills the parameters of BatchKeyCondition for each object of the list.
/// </summary>
procedure FillBatchKeys(AQuery: TFDQuery; AList: TList<TObject>; const AMetaData: TEntityMetaData);
var
  LKey, LCompany: TFDParam;
  I: Integer;
begin
  LKey := AQuery.ParamByName('PID');
  LCompany := nil;
  if Assigned(AMetaData.CompositeKeyField) then
    LCompany := AQuery.ParamByName('PCOMPANY');

  for I := 0 to AList.Count - 1 do
  begin
    LKey.Values[I] := TFastField.GetAsVariant(AList[I], AMetaData.PrimaryKeyOffset,
      AMetaData.PrimaryKeyTypeKind);
    if Assigned(LCompany) then
      LCompany.Values[I] := TFastField.GetAsVariant(AList[I], AMetaData.CompositeKeyOffset,
        AMetaData.CompositeKeyTypeKind);
  end;
end;

{ TBatchOperationHelper }

class procedure TBatchOperationHelper.Insert(
  AConnection: TFDConnection;
  const AList: TObject;
  AClassType: TClass;
  AGetColumns: TFunc<string, TStringList>;
  AQuoteIdentifier: TFunc<string, string>);
var
  LMetaData: TEntityMetaData;
  LPropMeta: TPropertyMeta;
  LTableName: string;
  LFields, LParams: string;
  LQuery: TFDQuery;
  LTableColumns: TStringList;
  LMappedProperties: TList<TPropertyMeta>;
  LObject: TObject;
  I, J: Integer;
  LValue: Variant;
  LLogManager: TLogManager;
  LCount: Integer;
  LColumnName: string;
  LGenericList: TList<TObject>;
  LCachedParams: TArray<TFDParam>;
  LParamTypes: TList<TFieldType>;
  LParamType: TFieldType;
begin
  if not Assigned(AList) then
    raise EBridgeConnectionError.Create('List cannot be null');

  // Hard cast to TList<TObject> for performance (layout compatibility for reference types)
  LGenericList := TList<TObject>(AList);
  LCount := LGenericList.Count;

  if LCount = 0 then
    Exit;

  if not Assigned(AQuoteIdentifier) then
    AQuoteIdentifier := function(S: string): string begin Result := S; end;

  LMetaData := TMetaDataManager.Instance.GetMetaData(AClassType);
  LTableName := LMetaData.TableName;
  LLogManager := TLogManager.GetInstance;

  LFields := '';
  LParams := '';
  LMappedProperties := TList<TPropertyMeta>.Create;
  LParamTypes := TList<TFieldType>.Create;
  LTableColumns := AGetColumns(LTableName);
  try
    for LPropMeta in LMetaData.AllProperties do
    begin
      if Assigned(LMetaData.PrimaryKeyField) and
         (LPropMeta.RttiField = LMetaData.PrimaryKeyField) and
         LMetaData.IsAutoIncrement then
        Continue;

      if LTableColumns.IndexOf(LPropMeta.ColumnName) = -1 then
        Continue;

      if not LFields.IsEmpty then
      begin
        LFields := LFields + ', ';
        LParams := LParams + ', ';
      end;

      LColumnName := AQuoteIdentifier(LPropMeta.ColumnName);
      LFields := LFields + LColumnName;

      LParamType := BatchParamDataType(AConnection, LGenericList, LPropMeta);
      if (LPropMeta.TypeKind = tkVariant) and (LParamType = ftUnknown) then
      begin
        LParams := LParams + 'NULL';
        Continue;
      end;

      LParams := LParams + ':P' + IntToStr(LMappedProperties.Count);
      LMappedProperties.Add(LPropMeta);
      LParamTypes.Add(LParamType);
    end;

    if LFields.IsEmpty then
      raise EBridgeConnectionError.CreateFmt('No mappable columns found for %s', [AClassType.ClassName]);

    LQuery := TFDQuery.Create(nil);
    try
      LQuery.Connection := AConnection;
      LQuery.SQL.Text := Format('INSERT INTO %s (%s) VALUES (%s)',
        [AQuoteIdentifier(LTableName), LFields, LParams]);

      LQuery.Params.ArraySize := LCount;

      // Cache params for faster access
      SetLength(LCachedParams, LMappedProperties.Count);
      for I := 0 to LMappedProperties.Count - 1 do
      begin
        LCachedParams[I] := LQuery.Params[I];
        if LParamTypes[I] <> ftUnknown then
          LCachedParams[I].DataType := LParamTypes[I];
      end;

      for I := 0 to LCount - 1 do
      begin
        LObject := LGenericList[I]; // Direct access
        
        for J := 0 to LMappedProperties.Count - 1 do
        begin
          LPropMeta := LMappedProperties[J];
          LValue := TDataMapper.ColumnValue(LObject, LPropMeta);
          // Access cached param directly
          LCachedParams[J].Values[I] := LValue;
        end;
      end;

      LQuery.Execute(LCount, 0);
      LLogManager.WriteLogInfo(Format('[InsertBatch] inserted %d records into %s', [LCount, LTableName]));
    finally
      LQuery.Free;
    end;
  finally
    LParamTypes.Free;
    LMappedProperties.Free;
    LTableColumns.Free;
  end;
end;

class procedure TBatchOperationHelper.Update(
  AConnection: TFDConnection;
  const AList: TObject;
  AClassType: TClass;
  AGetColumns: TFunc<string, TStringList>;
  AQuoteIdentifier: TFunc<string, string>);
var
  LMetaData: TEntityMetaData;
  LPropMeta: TPropertyMeta;
  LTableName: string;
  LSetClause: string;
  LQuery: TFDQuery;
  LTableColumns: TStringList;
  LMappedProperties: TList<TPropertyMeta>;
  LObject: TObject;
  I, J: Integer;
  LValue: Variant;
  LLogManager: TLogManager;
  LCount: Integer;
  LColumnName: string;
  LGenericList: TList<TObject>;
  LCachedParams: TArray<TFDParam>;
  LParamTypes: TList<TFieldType>;
  LParamType: TFieldType;
begin
  if not Assigned(AList) then raise EBridgeConnectionError.Create('List cannot be null');

  // Hard cast to TList<TObject> for performance
  LGenericList := TList<TObject>(AList);
  LCount := LGenericList.Count;

  if LCount = 0 then Exit;

  if not Assigned(AQuoteIdentifier) then AQuoteIdentifier := function(S: string): string begin Result := S; end;

  LMetaData := TMetaDataManager.Instance.GetMetaData(AClassType);
  LTableName := LMetaData.TableName;
  LLogManager := TLogManager.GetInstance;

  if not Assigned(LMetaData.PrimaryKeyField) then
    raise EBridgeConnectionError.Create('Primary key required for batch update');

  LSetClause := '';
  LMappedProperties := TList<TPropertyMeta>.Create;
  LParamTypes := TList<TFieldType>.Create;
  LTableColumns := AGetColumns(LTableName);
  try
    for LPropMeta in LMetaData.AllProperties do
    begin
      // The keys only go in the WHERE clause
      if (LPropMeta.RttiField = LMetaData.PrimaryKeyField) then Continue;
      if Assigned(LMetaData.CompositeKeyField) and
         (LPropMeta.RttiField = LMetaData.CompositeKeyField) then Continue;
      if LTableColumns.IndexOf(LPropMeta.ColumnName) = -1 then Continue;

      if not LSetClause.IsEmpty then LSetClause := LSetClause + ', ';

      LColumnName := AQuoteIdentifier(LPropMeta.ColumnName);

      LParamType := BatchParamDataType(AConnection, LGenericList, LPropMeta);
      if (LPropMeta.TypeKind = tkVariant) and (LParamType = ftUnknown) then
      begin
        LSetClause := LSetClause + LColumnName + ' = NULL';
        Continue;
      end;

      LSetClause := LSetClause + Format('%s = :P%d', [LColumnName, LMappedProperties.Count]);
      LMappedProperties.Add(LPropMeta);
      LParamTypes.Add(LParamType);
    end;

    LQuery := TFDQuery.Create(nil);
    try
      LQuery.Connection := AConnection;
      // UPDATE Table SET Col1=:P0 WHERE ID=:PID
      LQuery.SQL.Text := Format('UPDATE %s SET %s WHERE %s',
        [AQuoteIdentifier(LTableName), LSetClause, BatchKeyCondition(LMetaData, AQuoteIdentifier)]);

      LQuery.Params.ArraySize := LCount;

      // Cache params for faster access
      SetLength(LCachedParams, LMappedProperties.Count);
      for I := 0 to LMappedProperties.Count - 1 do
      begin
        LCachedParams[I] := LQuery.Params[I];
        if LParamTypes[I] <> ftUnknown then
          LCachedParams[I].DataType := LParamTypes[I];
      end;

      FillBatchKeys(LQuery, LGenericList, LMetaData);

      for I := 0 to LCount - 1 do
      begin
        LObject := LGenericList[I]; // Direct access
        
        // Set properties
        for J := 0 to LMappedProperties.Count - 1 do
        begin
          LPropMeta := LMappedProperties[J];
          LValue := TDataMapper.ColumnValue(LObject, LPropMeta);
          // Access cached param directly
          LCachedParams[J].Values[I] := LValue;
        end;
      end;

      LQuery.Execute(LCount, 0);
      LLogManager.WriteLogInfo(Format('[UpdateBatch] updated %d records in %s', [LCount, LTableName]));
    finally
      LQuery.Free;
    end;
  finally
    LParamTypes.Free;
    LMappedProperties.Free;
    LTableColumns.Free;
  end;
end;

class procedure TBatchOperationHelper.Delete(
  AConnection: TFDConnection;
  const AList: TObject;
  AClassType: TClass;
  AQuoteIdentifier: TFunc<string, string>);
var
  LMetaData: TEntityMetaData;
  LTableName: string;
  LQuery: TFDQuery;
  LLogManager: TLogManager;
  LCount: Integer;
  LGenericList: TList<TObject>;
begin
  if not Assigned(AList) then raise EBridgeConnectionError.Create('List cannot be null');
  
  // Hard cast to TList<TObject> for performance
  LGenericList := TList<TObject>(AList);
  LCount := LGenericList.Count;

  if LCount = 0 then Exit;

  if not Assigned(AQuoteIdentifier) then AQuoteIdentifier := function(S: string): string begin Result := S; end;

  LMetaData := TMetaDataManager.Instance.GetMetaData(AClassType);
  LTableName := LMetaData.TableName;
  LLogManager := TLogManager.GetInstance;

  if not Assigned(LMetaData.PrimaryKeyField) then
    raise EBridgeConnectionError.Create('Primary key required for batch delete');

  LQuery := TFDQuery.Create(nil);
  try
    LQuery.Connection := AConnection;
    LQuery.SQL.Text := Format('DELETE FROM %s WHERE %s',
      [AQuoteIdentifier(LTableName), BatchKeyCondition(LMetaData, AQuoteIdentifier)]);

    LQuery.Params.ArraySize := LCount;
    FillBatchKeys(LQuery, LGenericList, LMetaData);

    LQuery.Execute(LCount, 0);
    LLogManager.WriteLogInfo(Format('[DeleteBatch] deleted %d records from %s', [LCount, LTableName]));
  finally
    LQuery.Free;
  end;
end;



type
  TInItem = record
    Text: string;
    Quoted: Boolean;
  end;

function InvalidInValue(const AColumn: string): EBridgeConnectionError;
begin
  Result := EBridgeConnectionError.CreateFmt('Invalid value in the IN list of column %s', [AColumn]);
end;

/// <summary>
/// Splits the text of an IN criterion at the commas outside quotes.
/// </summary>
function SplitInText(const AText, AColumn: string): TArray<TInItem>;
var
  LItem: TInItem;
  LIndex, LStart, LLength: Integer;
  LClosed: Boolean;

  procedure SkipBlanks;
  begin
    while (LIndex <= LLength) and (AText[LIndex] <= ' ') do
      Inc(LIndex);
  end;

begin
  Result := nil;
  LLength := Length(AText);
  LIndex := 1;
  while LIndex <= LLength do
  begin
    SkipBlanks;
    LItem.Text := '';
    LItem.Quoted := (LIndex <= LLength) and (AText[LIndex] = '''');

    if LItem.Quoted then
    begin
      LClosed := False;
      Inc(LIndex);
      while (LIndex <= LLength) and not LClosed do
      begin
        if AText[LIndex] <> '''' then
          LItem.Text := LItem.Text + AText[LIndex]
        else if (LIndex < LLength) and (AText[LIndex + 1] = '''') then
        begin
          LItem.Text := LItem.Text + '''';
          Inc(LIndex);
        end
        else
          LClosed := True;
        Inc(LIndex);
      end;
      SkipBlanks;
      if not LClosed or ((LIndex <= LLength) and (AText[LIndex] <> ',')) then
        raise InvalidInValue(AColumn);
    end
    else
    begin
      LStart := LIndex;
      while (LIndex <= LLength) and (AText[LIndex] <> ',') do
        Inc(LIndex);
      LItem.Text := Trim(Copy(AText, LStart, LIndex - LStart));
    end;

    if LItem.Quoted or (LItem.Text <> '') then
      Result := Result + [LItem];
    Inc(LIndex); // the comma
  end;
end;

/// <summary>
/// Reads a plain decimal number. The RTL functions also accept hexadecimal and
/// exponents, which may be codes.
/// </summary>
function TryReadNumber(const AText: string; out AValue: Variant): Boolean;
var
  LDigits: string;
  LChar: Char;
  LInt64: Int64;
  LInteger: Integer;
  LDouble: Double;
begin
  LDigits := AText;
  if LDigits.StartsWith('-') or LDigits.StartsWith('+') then
    LDigits := LDigits.Substring(1);
  if LDigits.IsEmpty or LDigits.StartsWith('.') or LDigits.EndsWith('.') then
    Exit(False);
  for LChar in LDigits do
    if not CharInSet(LChar, ['0'..'9', '.']) then
      Exit(False);

  if LDigits.Contains('.') then
  begin
    Result := TryStrToFloat(AText, LDouble, TFormatSettings.Invariant);
    if Result then
      AValue := LDouble;
    Exit;
  end;

  Result := TryStrToInt64(AText, LInt64);
  if not Result then
    Exit;
  if (LInt64 >= Low(Integer)) and (LInt64 <= High(Integer)) then
  begin
    LInteger := LInt64;
    AValue := LInteger;
  end
  else
    AValue := LInt64;
end;

/// <summary>
/// Converts a text of an IN criterion to the type of the column. AMeta is empty when
/// the column is not mapped: then a quoted text stays a text, as in SQL.
/// </summary>
function InTextToValue(const AText: string; AQuoted: Boolean; const AMeta: TPropertyMeta;
  const AColumn: string): Variant;
var
  LText: string;
  LNumber: Variant;
  LDate: TDateTime;
  LDouble: Double;
  LCurrency: Currency;
  LTypeInfo: PTypeInfo;
begin
  LText := Trim(AText);

  case AMeta.TypeKind of
    tkInteger, tkInt64:
      begin
        if not TryReadNumber(LText, LNumber) or not VarIsOrdinal(LNumber) then
          raise InvalidInValue(AColumn);
        Result := LNumber;
      end;

    tkFloat:
      begin
        LTypeInfo := AMeta.RttiField.FieldType.Handle;
        if AMeta.IsCurrency then
        begin
          if not TryStrToCurr(LText, LCurrency, TFormatSettings.Invariant) then
            raise InvalidInValue(AColumn);
          Result := LCurrency;
        end
        else if LTypeInfo = TypeInfo(TTime) then
        begin
          if not TryStrToTime(LText, LDate, TFormatSettings.Invariant) then
            raise InvalidInValue(AColumn);
          Result := VarFromDateTime(LDate);
        end
        else if (LTypeInfo = TypeInfo(TDateTime)) or (LTypeInfo = TypeInfo(TDate)) then
        begin
          // SQL writes a space where ISO 8601 has the T.
          if (Length(LText) > 11) and (LText[11] = ' ') then
            LText[11] := 'T';
          if not TryISO8601ToDate(LText, LDate, True) then
            raise InvalidInValue(AColumn);
          Result := VarFromDateTime(LDate);
        end
        else
        begin
          if not TryStrToFloat(LText, LDouble, TFormatSettings.Invariant) then
            raise InvalidInValue(AColumn);
          Result := LDouble;
        end;
      end;

    tkEnumeration: // Boolean, the only enumeration that is a column
      if SameText(LText, 'true') or (LText = '1') then
        Result := True
      else if SameText(LText, 'false') or (LText = '0') then
        Result := False
      else
        raise InvalidInValue(AColumn);

    tkUString:
      Result := AText;
  else
    if AQuoted or not TryReadNumber(LText, Result) then
      Result := AText;
  end;
end;

function BuildInCondition(const ACriterion: TCriterion; const AParamName: string;
  AClass: TClass; out AParams: TParamValues): string;
var
  LMeta: TPropertyMeta;
  LCandidate: TPropertyMeta;
  LItem: TInItem;
  LNames: string;
  LParams: TParamValues;
  I: Integer;

  procedure AddValue(const AValue: Variant);
  var
    LName: string;
    LTypeKind: TTypeKind;
  begin
    LTypeKind := tkUnknown;
    if VarIsStr(AValue) then
      LTypeKind := tkUString;
    LName := AParamName + '_' + IntToStr(Length(LParams) + 1);
    LParams := LParams + [TParamValue.Create(LName, AValue, LTypeKind)];
    if LNames <> '' then
      LNames := LNames + ', ';
    LNames := LNames + ':' + LName;
  end;

  // A value that did not come from a text separated by commas.
  procedure AddTypedValue(const AValue: Variant);
  begin
    if VarIsNull(AValue) or VarIsEmpty(AValue) then
      Exit;
    if VarIsArray(AValue) then
      raise InvalidInValue(ACriterion.Column);

    if VarIsStr(AValue) then
      AddValue(InTextToValue(VarToStr(AValue), True, LMeta, ACriterion.Column))
    else if (LMeta.TypeKind = tkUString) and VarIsOrdinal(AValue) and not VarIsType(AValue, varBoolean) then
      AddValue(VarToStr(AValue))
    else
      AddValue(AValue);
  end;

begin
  LNames := '';
  LParams := nil;
  LMeta := Default(TPropertyMeta);
  if Assigned(AClass) then
    for LCandidate in TMetaDataManager.Instance.GetMetaData(AClass).AllProperties do
      if SameText(LCandidate.ColumnName, ACriterion.Column) then
      begin
        LMeta := LCandidate;
        Break;
      end;

  if VarIsArray(ACriterion.Value) then
  begin
    if VarArrayDimCount(ACriterion.Value) <> 1 then
      raise InvalidInValue(ACriterion.Column);
    for I := VarArrayLowBound(ACriterion.Value, 1) to VarArrayHighBound(ACriterion.Value, 1) do
      AddTypedValue(ACriterion.Value[I]);
  end
  else if VarIsStr(ACriterion.Value) then
  begin
    for LItem in SplitInText(VarToStr(ACriterion.Value), ACriterion.Column) do
      AddValue(InTextToValue(LItem.Text, LItem.Quoted, LMeta, ACriterion.Column));
  end
  else
    AddTypedValue(ACriterion.Value);

  AParams := LParams;
  if LNames = '' then
    Result := '1 = 0'
  else
    Result := ACriterion.Column + ' IN (' + LNames + ')';
end;

function GetComparisonOperator(const AOperator: TComparisonOperator): string;
begin
  case AOperator of
    coEqual: Result := '=';
    coGreater: Result := '>';
    coLess: Result := '<';
    coNotEqual: Result := '<>';
    coLike: Result := 'LIKE';
    coIN: Result := 'IN';
    coBetween: Result := 'BETWEEN';
    coGreaterEqual: Result := '>=';
    coLessEqual: Result := '<=';
    coIsNull: Result := 'IS NULL';
    coIsNotNull: Result := 'IS NOT NULL';
  end;
end;

function GetLogicOperator(const AOperator: TLogicOperator): string;
begin
  case AOperator of
    loAND: Result := ' AND ';
    loOR: Result := ' OR ';
  end;
end;

function FormatValue(const AValue: Variant; const AOperator: TComparisonOperator): string;
var
  LVarType: TVarType;
begin
  if (AOperator = coIsNull) or (AOperator = coIsNotNull) then
    Exit(''); // No value needed for IS NULL / IS NOT NULL

  if VarIsClear(AValue) or VarIsEmpty(AValue) then
    Exit('NULL');

  LVarType := VarType(AValue);

  case LVarType of
    varSmallint, varInteger, varSingle, varDouble, varCurrency,
    varShortInt, varByte, varWord, varLongWord, varInt64, varUInt64:
    begin
      Result := VarToStr(AValue);
    end;

    varBoolean:
    begin
      Result := '0';
      if AValue then
        Result := '1';
    end;

    varDate:
    begin
      Result := QuotedStr(FormatDateTime('yyyy-mm-dd', VarToDateTime(AValue)));
    end

    else
    begin
      Result := QuotedStr(VarToStr(AValue));
      if AOperator = coLike then
        Result := QuotedStr('%' + VarToStr(AValue) + '%');
    end;
  end;
end;

end.
