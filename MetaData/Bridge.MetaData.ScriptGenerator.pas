unit Bridge.MetaData.ScriptGenerator;

interface

uses
  System.SysUtils,
  System.Rtti,
  System.Classes,
  System.Variants,
  System.TypInfo,
  System.Generics.Collections,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Types,
  Bridge.Connection.Utils,
  Bridge.MetaData.Attributes,
  Bridge.MetaData.Manager,
  Bridge.MetaData.Mapper,
  Bridge.MetaData.Consts,
  Bridge.FastRtti;

type
  TWhereClauseResult = record
    Clause: string;
    ParamValues: TParamValues;
  end;

  /// <summary>
  /// Result record for cursor-based SELECT generation
  /// </summary>
  TCursorSelectResult = record
    SQL: string;
    ParamValues: TParamValues;
  end;

  TMetaDataScriptGenerator = class
  private
    FConnection: IConnection;
    // The connection that owns this generator, without a reference to it.
    FOwner: Pointer;
    FMetaDataManager: TMetaDataManager;

    function Connection: IConnection;

    function GenerateWhereClause(AObject: TObject; const AMetaData: TEntityMetaData): TWhereClauseResult;
    function EnsureUniqueOrdering(const AOrderBy: TArray<TOrderByItem>; const AMetaData: TEntityMetaData): TArray<TOrderByItem>;
    function LimitSelect(const ASQL: string; ALimit: Integer): string;

  public
    constructor Create(AConnection: IConnection);
    /// <summary>
    /// For the generator that the connection itself creates and frees: a reference
    /// to the connection would keep it in memory forever.
    /// </summary>
    constructor CreateOwned(const AOwner: IConnection);
    destructor Destroy; override;

    function GenerateInsertScript(AObject: TObject): TScriptInsert;
    function GenerateUpdateScript(AObject: TObject): TScriptUpdate;
    function GenerateDeleteScript(AObject: TObject): TScriptDelete;

    /// <summary>
    /// Generates a SELECT statement with cursor-based pagination (keyset pagination).
    /// </summary>
    /// <param name="AClass">Entity class type</param>
    /// <param name="ALastItem">Last item from previous page (cursor), or nil for first page</param>
    /// <param name="AOrderBy">Array of fields to order by</param>
    /// <param name="APageSize">Number of records to fetch</param>
    /// <param name="AAdditionalFilters">Optional additional WHERE conditions</param>
    /// <returns>SQL statement with parameters for cursor pagination</returns>
    function GenerateCursorSelect(
      AClass: TClass;
      ALastItem: TObject;
      const AOrderBy: TArray<TOrderByItem>;
      APageSize: Integer;
      ACriteria: TList<TCriterion> = nil): TCursorSelectResult;

    /// <summary>
    /// Generates a SELECT statement from a list of criteria.
    /// Supports nested grouping and complex conditions.
    /// </summary>
    function GenerateSelect(
      AClass: TClass;
      const ACriteria: TList<TCriterion>;
      const AOrderBy: TArray<TOrderByItem>;
      ALimit: Integer): TCursorSelectResult;

    function GenerateCreateTableScript(AClass: TClass): string;
    function GetTableName(AObject: TObject): string;
  end;

implementation

uses
  System.DateUtils,
  System.StrUtils;

{ TMetaDataScriptGenerator }

constructor TMetaDataScriptGenerator.Create(AConnection: IConnection);
begin
  inherited Create;
  FConnection := AConnection;
  FMetaDataManager := TMetaDataManager.Instance;
end;

constructor TMetaDataScriptGenerator.CreateOwned(const AOwner: IConnection);
begin
  Create(nil);
  FOwner := Pointer(AOwner);
end;

function TMetaDataScriptGenerator.Connection: IConnection;
begin
  if Assigned(FOwner) then
    Result := IConnection(FOwner)
  else
    Result := FConnection;
end;

destructor TMetaDataScriptGenerator.Destroy;
begin
  FConnection := nil;
  inherited;
end;

/// <summary>
/// Value of the last item to compare with the column: a TDateTime goes as a date, as it was
/// written. A [NullIfZero] zero remains zero, since nothing compares with NULL.
/// </summary>
function CursorValue(AItem: TObject; const AMeta: TPropertyMeta): Variant;
begin
  if AMeta.NullIfZero then
    Result := TDataMapper.PropertyValue(AItem, AMeta)
  else
    Result := TDataMapper.ColumnValue(AItem, AMeta);
end;

/// <summary>
/// Limits the SELECT in the syntax of the connection.
/// </summary>
function TMetaDataScriptGenerator.LimitSelect(const ASQL: string; ALimit: Integer): string;
var
  LConnection: IConnection;
  LLimiter: ISelectLimiter;
begin
  LConnection := Connection;
  if LConnection = nil then
    Result := ASQL + ' LIMIT ' + IntToStr(ALimit)
  else if Supports(LConnection, ISelectLimiter, LLimiter) then
    Result := LLimiter.LimitSelect(ASQL, ALimit)
  else
    Result := ASQL + LConnection.GetLimitClause(ALimit);
end;

function TMetaDataScriptGenerator.GenerateInsertScript(AObject: TObject): TScriptInsert;
var
  LMetaData: TEntityMetaData;
  LPropMeta: TPropertyMeta;
  LFields: string;
  LParams: string;
  LValue: Variant;

  LColumnName: string;
  LParamIndex: Integer;
  LParamName: string;
  LParamList: TArray<TParamValue>;
begin
  Result.Fields := '';
  Result.Params := '';
  SetLength(Result.ParamValues, 0);

  if not Assigned(AObject) then
    raise EBridgeMetaDataError.Create(TMetaDataConsts.NULL_OBJECT);

  LMetaData := FMetaDataManager.GetMetaData(AObject);

  LParamIndex := 0;
  
  for LPropMeta in LMetaData.AllProperties do
  begin
    LColumnName := LPropMeta.ColumnName;

    if Assigned(LMetaData.PrimaryKeyField) and (LPropMeta.RttiField = LMetaData.PrimaryKeyField) and LMetaData.IsAutoIncrement then
      Continue;

    // Null for a [NullIfZero] zero; varDate for TDateTime.
    LValue := TDataMapper.ColumnValue(AObject, LPropMeta);

    // Build field list
    if not LFields.IsEmpty then
      LFields := LFields + ', ';
    LFields := LFields + LColumnName;

    if not LParams.IsEmpty then
      LParams := LParams + ', ';

    // Null (Variant properties) is written as a literal: FireDAC rejects a null
    // parameter whose data type it cannot infer.
    if VarIsNull(LValue) or VarIsEmpty(LValue) then
    begin
      LParams := LParams + 'NULL';
      Continue;
    end;

    // Build parameter placeholder list
    LParamName := 'p' + IntToStr(LParamIndex);
    LParams := LParams + ':' + LParamName;

    // Add parameter value
    SetLength(LParamList, Length(LParamList) + 1);
    LParamList[High(LParamList)] := TParamValue.Create(LParamName, LValue, LPropMeta.TypeKind);

    Inc(LParamIndex);
  end;

  Result.Fields := LFields;
  Result.Params := LParams;
  Result.ParamValues := LParamList;
end;

/// <summary>
/// Ensures unique ordering by automatically appending CompositeKey and PrimaryKey
/// if they are not already present in the ORDER BY clause.
/// This is critical for cursor pagination to guarantee deterministic, unique ordering.
/// </summary>
function TMetaDataScriptGenerator.EnsureUniqueOrdering(
  const AOrderBy: TArray<TOrderByItem>; 
  const AMetaData: TEntityMetaData): TArray<TOrderByItem>;
var
  LResult: TArray<TOrderByItem>;
  LHasCompositeKey: Boolean;
  LHasPrimaryKey: Boolean;
  I: Integer;
  LCompositePropName: string;
  LPrimaryPropName: string;
begin
  // Start with the provided ORDER BY
  LResult := Copy(AOrderBy, 0, Length(AOrderBy));
  
  // Determine property names for CompositeKey and PrimaryKey
  if Assigned(AMetaData.CompositeKeyField) then
    LCompositePropName := AMetaData.CompositeKeyField.Name.Substring(1) // Remove 'F' prefix
  else
    LCompositePropName := '';
    
  if Assigned(AMetaData.PrimaryKeyField) then
    LPrimaryPropName := AMetaData.PrimaryKeyField.Name.Substring(1) // Remove 'F' prefix
  else
    LPrimaryPropName := '';
  
  // Check if CompositeKey and PrimaryKey are already in the ORDER BY
  LHasCompositeKey := LCompositePropName.IsEmpty; // If no composite key, mark as "has it"
  LHasPrimaryKey := LPrimaryPropName.IsEmpty;     // If no primary key, mark as "has it"
  
  for I := 0 to High(AOrderBy) do
  begin
    if not LCompositePropName.IsEmpty and SameText(AOrderBy[I].PropertyName, LCompositePropName) then
      LHasCompositeKey := True;
      
    if not LPrimaryPropName.IsEmpty and SameText(AOrderBy[I].PropertyName, LPrimaryPropName) then
      LHasPrimaryKey := True;
  end;
  
  // Append CompositeKey if missing (it comes before PrimaryKey for proper tie-breaking)
  if not LHasCompositeKey then
  begin
    SetLength(LResult, Length(LResult) + 1);
    LResult[High(LResult)] := TOrderByItem.Create(LCompositePropName, False); // ASC by default
  end;
  
  // Append PrimaryKey if missing (final tie-breaker)
  if not LHasPrimaryKey then
  begin
    SetLength(LResult, Length(LResult) + 1);
    LResult[High(LResult)] := TOrderByItem.Create(LPrimaryPropName, False); // ASC by default
  end;
  
  Result := LResult;
end;

function TMetaDataScriptGenerator.GenerateUpdateScript(AObject: TObject): TScriptUpdate;
var
  LMetaData: TEntityMetaData;
  LPropMeta: TPropertyMeta;
  LSetClause: string;
  LValue: Variant;
  LColumnName: string;
  LIsKey: Boolean;
  LParamIndex: Integer;
  LParamName: string;
  LParamList: TArray<TParamValue>;
  LWhereResult: TWhereClauseResult;
begin
  Result.Structure := '';
  Result.WhereClause := '';
  SetLength(Result.ParamValues, 0);
  SetLength(Result.WhereParamValues, 0);

  if not Assigned(AObject) then
    raise EBridgeMetaDataError.Create(TMetaDataConsts.NULL_OBJECT);

  LMetaData := FMetaDataManager.GetMetaData(AObject);
  LParamIndex := 0;

  for LPropMeta in LMetaData.AllProperties do
  begin
    LIsKey := Assigned(LMetaData.PrimaryKeyField) and (LPropMeta.RttiField = LMetaData.PrimaryKeyField);
    if not LIsKey then
      LIsKey := Assigned(LMetaData.CompositeKeyField) and (LPropMeta.RttiField = LMetaData.CompositeKeyField);

    if LIsKey then
      Continue;

    LColumnName := LPropMeta.ColumnName;

    // Null for a [NullIfZero] zero; varDate for TDateTime.
    LValue := TDataMapper.ColumnValue(AObject, LPropMeta);

    if not LSetClause.IsEmpty then
      LSetClause := LSetClause + ', ';

    // Null goes as a literal, as in GenerateInsertScript.
    if VarIsNull(LValue) or VarIsEmpty(LValue) then
    begin
      LSetClause := LSetClause + LColumnName + ' = NULL';
      Continue;
    end;

    // Build SET clause with parameters
    LParamName := 'p' + IntToStr(LParamIndex);
    LSetClause := LSetClause + LColumnName + ' = :' + LParamName;

    // Add parameter value
    SetLength(LParamList, Length(LParamList) + 1);
    LParamList[High(LParamList)] := TParamValue.Create(LParamName, LValue, LPropMeta.TypeKind);

    Inc(LParamIndex);
  end;

  // Generate WHERE clause with parameters
  LWhereResult := GenerateWhereClause(AObject, LMetaData);

  Result.Structure := LSetClause;
  Result.WhereClause := LWhereResult.Clause;
  Result.ParamValues := LParamList;
  Result.WhereParamValues := LWhereResult.ParamValues;
end;

function TMetaDataScriptGenerator.GenerateDeleteScript(AObject: TObject): TScriptDelete;
var
  LMetaData: TEntityMetaData;
  LWhereResult: TWhereClauseResult;
begin
  if not Assigned(AObject) then
    raise EBridgeMetaDataError.Create(TMetaDataConsts.NULL_OBJECT);

  LMetaData := FMetaDataManager.GetMetaData(AObject);
  LWhereResult := GenerateWhereClause(AObject, LMetaData);
  
  Result.WhereClause := LWhereResult.Clause;
  Result.WhereParamValues := LWhereResult.ParamValues;
end;

function TMetaDataScriptGenerator.GenerateWhereClause(AObject: TObject; const AMetaData: TEntityMetaData): TWhereClauseResult;
var
  LColumnName: string;
  LValue: Variant;
  LParamName: string;
  LParamIndex: Integer;
begin
  // [CompositeKey] alone is the company: the command would reach all of its rows.
  if Assigned(AMetaData.CompositeKeyField) and not Assigned(AMetaData.PrimaryKeyField) then
    raise EBridgeConnectionError.Create('Primary key not found for ' + AObject.ClassName);

  Result.Clause := '';
  SetLength(Result.ParamValues, 0);
  LParamIndex := 0;

  if Assigned(AMetaData.PrimaryKeyField) then
  begin
    LColumnName := AMetaData.PrimaryKeyColumn;
    LValue := TFastField.GetAsVariant(AObject, AMetaData.PrimaryKeyOffset, AMetaData.PrimaryKeyTypeKind);
    
    LParamName := 'pk' + IntToStr(LParamIndex);
    Result.Clause := LColumnName + ' = :' + LParamName;
    
    SetLength(Result.ParamValues, Length(Result.ParamValues) + 1);
    Result.ParamValues[High(Result.ParamValues)] := TParamValue.Create(LParamName, LValue, AMetaData.PrimaryKeyTypeKind);
    Inc(LParamIndex);
  end;

  if Assigned(AMetaData.CompositeKeyField) then
  begin
    LColumnName := AMetaData.CompositeKeyColumn;
    LValue := TFastField.GetAsVariant(AObject, AMetaData.CompositeKeyOffset, AMetaData.CompositeKeyTypeKind);

    if not Result.Clause.IsEmpty then
      Result.Clause := Result.Clause + ' AND ';

    LParamName := 'pk' + IntToStr(LParamIndex);
    Result.Clause := Result.Clause + LColumnName + ' = :' + LParamName;
    
    SetLength(Result.ParamValues, Length(Result.ParamValues) + 1);
    Result.ParamValues[High(Result.ParamValues)] := TParamValue.Create(LParamName, LValue, AMetaData.CompositeKeyTypeKind);
  end;
end;

function TMetaDataScriptGenerator.GetTableName(AObject: TObject): string;
begin
  Result := FMetaDataManager.GetTableName(AObject);
end;

function TMetaDataScriptGenerator.GenerateCreateTableScript(AClass: TClass): string;
var
  LMetaData: TEntityMetaData;
  LPropMeta: TPropertyMeta;
  LSQL: string;
  LColumnDef: string;
begin
  LMetaData := FMetaDataManager.GetMetaData(AClass);
  LSQL := 'CREATE TABLE ' + LMetaData.TableName + ' (';
  
  for LPropMeta in LMetaData.AllProperties do
  begin
    LColumnDef := LPropMeta.ColumnName;
    
    // Type Mapping
    case LPropMeta.TypeKind of
      tkInteger, tkInt64: LColumnDef := LColumnDef + ' INTEGER';
      tkFloat: 
        if Assigned(LPropMeta.RttiField) and SameText(LPropMeta.RttiField.FieldType.Name, 'TDateTime') then
          LColumnDef := LColumnDef + ' DATETIME'
        else
          LColumnDef := LColumnDef + ' REAL';
      tkString, tkUString, tkChar, tkWChar, tkLString, tkWString:
        LColumnDef := LColumnDef + ' TEXT';
    else
      LColumnDef := LColumnDef + ' TEXT';
    end;

    // Primary Key
    if Assigned(LMetaData.PrimaryKeyField) and (LPropMeta.RttiField = LMetaData.PrimaryKeyField) then
    begin
      LColumnDef := LColumnDef + ' PRIMARY KEY';
      if LMetaData.IsAutoIncrement then
        LColumnDef := LColumnDef + ' AUTOINCREMENT';
    end;

    LSQL := LSQL + LColumnDef + ', ';
  end;
  
  // Remove last comma
  if LSQL.EndsWith(', ') then
    LSQL := LSQL.Substring(0, LSQL.Length - 2);
    
  LSQL := LSQL + ')';
  Result := LSQL;
end;

function TMetaDataScriptGenerator.GenerateCursorSelect(
  AClass: TClass;
  ALastItem: TObject;
  const AOrderBy: TArray<TOrderByItem>;
  APageSize: Integer;
  ACriteria: TList<TCriterion>): TCursorSelectResult;
var
  LMetaData: TEntityMetaData;
  LTableName: string;
  LSelectClause: string;
  LWhereClause: string;
  LOrderClause: string;
  LParamList: TArray<TParamValue>;
  LParamIndex: Integer;
  LOrderByCount: Integer;
  I, J, K: Integer;
  LPropMeta: TPropertyMeta;
  LPreviousMeta: TPropertyMeta;
  LColumnName: string;
  LCursorCondition: string;
  LSubCondition: string;
  LValue: Variant;
  LParamName: string;
  LCriterion: TCriterion;
  LOperator: string;
  LOrderBy: TArray<TOrderByItem>;
  LInParams: TParamValues;
  LSelect: string;
begin
  Result.SQL := '';
  SetLength(Result.ParamValues, 0);
  
  if not Assigned(AClass) then
    raise EBridgeMetaDataError.Create('AClass cannot be nil');
    
  LMetaData := FMetaDataManager.GetMetaData(AClass);
  LTableName := LMetaData.TableName;
  LParamIndex := 0;
  SetLength(LParamList, 0);
  
  // Build SELECT clause
  LSelectClause := 'SELECT * FROM ' + LTableName;
  
  // Ensure unique ordering by automatically adding CompositeKey and PrimaryKey to ORDER BY
  // This is critical for cursor pagination to work correctly
  LOrderBy := EnsureUniqueOrdering(AOrderBy, LMetaData);
  
  // Build WHERE clause from additional filters
  LWhereClause := '';
  if Assigned(ACriteria) then
  begin
    for I := 0 to ACriteria.Count - 1 do
    begin
      LCriterion := ACriteria[I];
      
      // As in GenerateSelect: no operator after an opening or before a closing.
      if not LWhereClause.IsEmpty and
         (ACriteria[I - 1].CriterionType <> ctOpenGroup) and
         (LCriterion.CriterionType <> ctCloseGroup) then
        LWhereClause := LWhereClause + ' ' + GetLogicOperator(LCriterion.LogicOperator) + ' ';

      if LCriterion.CriterionType <> ctCondition then
      begin
        if LCriterion.CriterionType = ctOpenGroup then
          LWhereClause := LWhereClause + '('
        else
          LWhereClause := LWhereClause + ')';
        Continue;
      end;
        
      LParamName := 'f' + IntToStr(LParamIndex);
      LOperator := LCriterion.SQLOperator;
      
      if (LOperator = 'IS NULL') or (LOperator = 'IS NOT NULL') then
      begin
         LWhereClause := LWhereClause + LCriterion.Column + ' ' + LOperator;
      end
      else if SameText(LOperator, 'IN') then
      begin
         LWhereClause := LWhereClause + BuildInCondition(LCriterion, LParamName, AClass, LInParams);
         LParamList := LParamList + LInParams;
      end
      else if LOperator = 'BETWEEN' then
      begin
         LWhereClause := LWhereClause + LCriterion.Column + ' BETWEEN :' + LParamName + '_1 AND :' + LParamName + '_2';
         
         SetLength(LParamList, Length(LParamList) + 1);
         LParamList[High(LParamList)] := TParamValue.Create(LParamName + '_1', LCriterion.Value, tkUnknown);
         
         SetLength(LParamList, Length(LParamList) + 1);
         LParamList[High(LParamList)] := TParamValue.Create(LParamName + '_2', LCriterion.Value2, tkUnknown);
      end
      else
      begin
        LWhereClause := LWhereClause + LCriterion.Column + ' ' + LOperator + ' :' + LParamName;
        
        SetLength(LParamList, Length(LParamList) + 1);
        LParamList[High(LParamList)] := TParamValue.Create(LParamName, LCriterion.Value, tkUnknown);
      end;

      Inc(LParamIndex);
    end;
  end;
  
  // Build cursor WHERE clause if ALastItem is provided
  if Assigned(ALastItem) then
  begin
    LOrderByCount := Length(LOrderBy);
    
    if LOrderByCount = 0 then
    begin
      // Fallback: use PK if no order specified
      if not Assigned(LMetaData.PrimaryKeyField) then
        raise EBridgeMetaDataError.Create('Cannot paginate without ORDER BY or Primary Key');
        
      LColumnName := LMetaData.PrimaryKeyColumn;
      LValue := TFastField.GetAsVariant(ALastItem, LMetaData.PrimaryKeyOffset, LMetaData.PrimaryKeyTypeKind);
      
      LParamName := 'c' + IntToStr(LParamIndex);
      LCursorCondition := LColumnName + ' > :' + LParamName;
      
      SetLength(LParamList, Length(LParamList) + 1);
      LParamList[High(LParamList)] := TParamValue.Create(LParamName, LValue, LMetaData.PrimaryKeyTypeKind);
    end
    else
    begin
      // Build complex cursor condition: (Col1 > Val1) OR (Col1 = Val1 AND Col2 > Val2) OR ...
      LCursorCondition := '';
      
      for I := 0 to LOrderByCount - 1 do
      begin
        // Find property metadata for this order field
        LPropMeta := Default(TPropertyMeta);
        for J := 0 to High(LMetaData.AllProperties) do
        begin
          // Compare property name with field name (removing 'F' prefix)
          if SameText(LMetaData.AllProperties[J].RttiField.Name.Substring(1), LOrderBy[I].PropertyName) then
          begin
            LPropMeta := LMetaData.AllProperties[J];
            Break;
          end;
        end;
        
        if not Assigned(LPropMeta.RttiField) then
          raise EBridgeMetaDataError.CreateFmt('Property %s not found in %s', [LOrderBy[I].PropertyName, AClass.ClassName]);
          
        LColumnName := LPropMeta.ColumnName;
        
        // Check if this is the primary key field - use PK metadata for correct offset
        if Assigned(LMetaData.PrimaryKeyField) and (LPropMeta.RttiField = LMetaData.PrimaryKeyField) then
          LValue := TFastField.GetAsVariant(ALastItem, LMetaData.PrimaryKeyOffset, LMetaData.PrimaryKeyTypeKind)
        else
          LValue := CursorValue(ALastItem, LPropMeta);
        
        // Build sub-condition for this level
        LSubCondition := '';
        
        // Add equality conditions for all previous columns
        for J := 0 to I - 1 do
        begin
          LPreviousMeta := Default(TPropertyMeta);
          for K := 0 to High(LMetaData.AllProperties) do
          begin
            // Compare property name with field name (removing 'F' prefix)
            if SameText(LMetaData.AllProperties[K].RttiField.Name.Substring(1), LOrderBy[J].PropertyName) then
            begin
              LPreviousMeta := LMetaData.AllProperties[K];
              Break;
            end;
          end;
          
          LParamName := 'c' + IntToStr(LParamIndex);
          LSubCondition := LSubCondition + LPreviousMeta.ColumnName + ' = :' + LParamName + ' AND ';
          
          SetLength(LParamList, Length(LParamList) + 1);
          
          // Check if this is the primary key field
          if Assigned(LMetaData.PrimaryKeyField) and (LPreviousMeta.RttiField = LMetaData.PrimaryKeyField) then
          begin
            LParamList[High(LParamList)] := TParamValue.Create(
              LParamName, 
              TFastField.GetAsVariant(ALastItem, LMetaData.PrimaryKeyOffset, LMetaData.PrimaryKeyTypeKind),
              LMetaData.PrimaryKeyTypeKind);
          end
          else
          begin
            LParamList[High(LParamList)] := TParamValue.Create(
              LParamName, 
              CursorValue(ALastItem, LPreviousMeta),
              LPreviousMeta.TypeKind);
          end;
          
          Inc(LParamIndex);
        end;
        
        // Add comparison for current column (> for ASC, < for DESC)
        LParamName := 'c' + IntToStr(LParamIndex);
        if LOrderBy[I].Descending then
          LSubCondition := LSubCondition + LColumnName + ' < :' + LParamName
        else
          LSubCondition := LSubCondition + LColumnName + ' > :' + LParamName;
          
        SetLength(LParamList, Length(LParamList) + 1);
        
        // Use the correct type for the parameter (already extracted LValue with correct offset above)
        if Assigned(LMetaData.PrimaryKeyField) and (LPropMeta.RttiField = LMetaData.PrimaryKeyField) then
          LParamList[High(LParamList)] := TParamValue.Create(LParamName, LValue, LMetaData.PrimaryKeyTypeKind)
        else
          LParamList[High(LParamList)] := TParamValue.Create(LParamName, LValue, LPropMeta.TypeKind);
          
        Inc(LParamIndex);
        
        // Wrap in parentheses and add to cursor condition
        if not LCursorCondition.IsEmpty then
          LCursorCondition := LCursorCondition + ' OR ';
        LCursorCondition := LCursorCondition + '(' + LSubCondition + ')';
      end;
    end;
    
    // Combine cursor condition with additional filters
    if not LWhereClause.IsEmpty then
      // The parentheses keep an OR between the filters from escaping the cursor.
      LWhereClause := '(' + LWhereClause + ') AND (' + LCursorCondition + ')'
    else
      LWhereClause := LCursorCondition;
  end;
  
  // Build ORDER BY clause
  LOrderClause := '';
  if Length(LOrderBy) > 0 then
  begin
    for I := 0 to High(LOrderBy) do
    begin
      // Find column name for property
      LPropMeta := Default(TPropertyMeta);
      for J := 0 to High(LMetaData.AllProperties) do
      begin
        // Compare property name with field name (removing 'F' prefix)
        if SameText(LMetaData.AllProperties[J].RttiField.Name.Substring(1), LOrderBy[I].PropertyName) then
        begin
          LPropMeta := LMetaData.AllProperties[J];
          Break;
        end;
      end;
      
      if Assigned(LPropMeta.RttiField) then
      begin
        if not LOrderClause.IsEmpty then
          LOrderClause := LOrderClause + ', ';
          
        LOrderClause := LOrderClause + LPropMeta.ColumnName;
        if LOrderBy[I].Descending then
          LOrderClause := LOrderClause + ' DESC'
        else
          LOrderClause := LOrderClause + ' ASC';
      end;
    end;
  end;
  
  // Assemble final SQL
  Result.SQL := LSelectClause;
  if not LWhereClause.IsEmpty then
    Result.SQL := Result.SQL + ' WHERE ' + LWhereClause;
  if not LOrderClause.IsEmpty then
    Result.SQL := Result.SQL + ' ORDER BY ' + LOrderClause;
  
  LSelect := Result.SQL;
  Result.SQL := LimitSelect(LSelect, APageSize);
  // A connection of the application may have no clause: a page is never the whole table.
  if Result.SQL = LSelect then
    Result.SQL := LSelect + ' LIMIT ' + IntToStr(APageSize);
    
  Result.ParamValues := LParamList;
end;

function TMetaDataScriptGenerator.GenerateSelect(
  AClass: TClass;
  const ACriteria: TList<TCriterion>;
  const AOrderBy: TArray<TOrderByItem>;
  ALimit: Integer): TCursorSelectResult;
var
  LMetaData: TEntityMetaData;
  LTableName: string;
  LSelectClause: string;
  LWhereClause: string;
  LOrderClause: string;
  LParamList: TList<TParamValue>; // Use TList temporarily for dynamic sizing
  LParamValuesArray: TParamValues;
  LParamIndex: Integer;
  Criterion: TCriterion;
  PrevCriterion: TCriterion;
  I: Integer;
  LPropMeta: TPropertyMeta;
  J: Integer;
  LParamName: string;
  IsFirst: Boolean;
  LInParams: TParamValues;
begin
  Result.SQL := '';
  SetLength(Result.ParamValues, 0);

  if not Assigned(AClass) then
    raise EBridgeMetaDataError.Create('AClass cannot be nil');

  LMetaData := FMetaDataManager.GetMetaData(AClass);
  LTableName := LMetaData.TableName;
  LParamList := TList<TParamValue>.Create;
  try
    // Build SELECT clause
    LSelectClause := 'SELECT * FROM ' + LTableName;

    // Build WHERE clause
    LWhereClause := '';
    LParamIndex := 0;
    
    if (ACriteria <> nil) and (ACriteria.Count > 0) then
    begin
      IsFirst := True;
      // Initialize PrevCriterion with a dummy value
      PrevCriterion.CriterionType := ctCondition;
      PrevCriterion.LogicOperator := loAND; 

      for I := 0 to ACriteria.Count - 1 do
      begin
        Criterion := ACriteria[I];

        // Append Logic Operator
        // Rule: Append Op if NOT IsFirst AND Prev <> OpenGroup AND Curr <> CloseGroup
        if (not IsFirst) and 
           (PrevCriterion.CriterionType <> ctOpenGroup) and 
           (Criterion.CriterionType <> ctCloseGroup) then
        begin
           // GetLogicOperator is likely in Bridge.Connection.Utils
           // If not available, we map manually:
           case Criterion.LogicOperator of
             loAND: LWhereClause := LWhereClause + ' AND ';
             loOR:  LWhereClause := LWhereClause + ' OR ';
           end;
        end;

        case Criterion.CriterionType of
          ctCondition:
            begin
              LParamName := 'p' + IntToStr(LParamIndex);
              
              if SameText(Criterion.SQLOperator, 'BETWEEN') then
              begin
                 LWhereClause := LWhereClause + Criterion.Column + ' BETWEEN :' + LParamName + '_1 AND :' + LParamName + '_2';
                 LParamList.Add(TParamValue.Create(LParamName + '_1', Criterion.Value, tkUnknown));
                 LParamList.Add(TParamValue.Create(LParamName + '_2', Criterion.Value2, tkUnknown));
              end
              else if SameText(Criterion.SQLOperator, 'IN') then
              begin
                 LWhereClause := LWhereClause + BuildInCondition(Criterion, LParamName, AClass, LInParams);
                 LParamList.AddRange(LInParams);
              end
              else if SameText(Criterion.SQLOperator, 'IS NULL') then
                 LWhereClause := LWhereClause + Criterion.Column + ' IS NULL'
              else if SameText(Criterion.SQLOperator, 'IS NOT NULL') then
                 LWhereClause := LWhereClause + Criterion.Column + ' IS NOT NULL'
              else
              begin
                // Standard Operator (=, >, <, LIKE, etc)
                LWhereClause := LWhereClause + Criterion.Column + ' ' + Criterion.SQLOperator + ' :' + LParamName;
                LParamList.Add(TParamValue.Create(LParamName, Criterion.Value, tkUnknown));
              end;
              
              Inc(LParamIndex);
            end;
          ctOpenGroup:
            begin
              LWhereClause := LWhereClause + '(';
            end;
          ctCloseGroup:
            begin
              LWhereClause := LWhereClause + ')';
            end;
        end;

        PrevCriterion := Criterion;
        IsFirst := False;
      end;
    end;

    // Build ORDER BY clause
    LOrderClause := '';
    if Length(AOrderBy) > 0 then
    begin
      for I := 0 to High(AOrderBy) do
      begin
        // Reuse the property-to-column mapping logic
        LPropMeta := Default(TPropertyMeta);
        for J := 0 to High(LMetaData.AllProperties) do
        begin
          if SameText(LMetaData.AllProperties[J].RttiField.Name.Substring(1), AOrderBy[I].PropertyName) then
          begin
            LPropMeta := LMetaData.AllProperties[J];
            Break;
          end;
        end;
        
        // If not found, assume it is already a column name
        if Assigned(LPropMeta.RttiField) then
          LParamName := LPropMeta.ColumnName
        else
          LParamName := AOrderBy[I].PropertyName;

        if not LOrderClause.IsEmpty then
          LOrderClause := LOrderClause + ', ';
          
        LOrderClause := LOrderClause + LParamName;
        if AOrderBy[I].Descending then
          LOrderClause := LOrderClause + ' DESC'
        else
          LOrderClause := LOrderClause + ' ASC';
      end;
    end;

    // Assemble final SQL
    Result.SQL := LSelectClause;
    if not LWhereClause.IsEmpty then
      Result.SQL := Result.SQL + ' WHERE ' + LWhereClause;
    if not LOrderClause.IsEmpty then
      Result.SQL := Result.SQL + ' ORDER BY ' + LOrderClause;

    if ALimit > 0 then
      Result.SQL := LimitSelect(Result.SQL, ALimit);

    // Convert TList to TArray
    SetLength(LParamValuesArray, LParamList.Count);
    for I := 0 to LParamList.Count - 1 do
      LParamValuesArray[I] := LParamList[I];
    Result.ParamValues := LParamValuesArray;

  finally
    LParamList.Free;
  end;
end;

end.
