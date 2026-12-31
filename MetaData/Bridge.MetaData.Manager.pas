unit Bridge.MetaData.Manager;

interface

uses
  System.SysUtils,
  System.Rtti,
  System.TypInfo,
  System.Variants,
  System.Classes,
  System.Generics.Collections,
  Bridge.MetaData.Attributes,
  Bridge.MetaData.Consts,
  Bridge.MetaData.Types,
  Bridge.FastRtti;

type

  TMetaDataHelper = class helper for TObject
  public
    function Column(const APropertyName: string): string;
    function ApplySoftDelete: Boolean;
    function ApplyRestore: Boolean;
  end;

  TMetaDataUtils = class
  public
    class function NameOf<T: class>(const APropName: string): string; overload;
    class function NameOf(AClass: TClass; const APropName: string): string; overload;
    class function ColumnOf<T: class>(const APropName: string): string; overload;
    class function ColumnOf(AClass: TClass; const APropName: string): string; overload;
  end;

  TReservedVocabulary = class
  public
    const KEY = '{ID}';
    const COMPOSITE_KEY = '{EMPRESA}';
  end;

  // Singleton para gerenciar metadados RTTI com cache
  TMetaDataManager = class
  private
    class var FInstance: TMetaDataManager;
    class var FContext: TRttiContext;
    class var FLock: TObject;

    // By class, not by name: two units may declare classes with the same name.
    FMetaDataCache: TDictionary<TClass, TEntityMetaData>;

    constructor Create;

    function BuildMetaData(AClassType: TClass): TEntityMetaData;
    function ExtractTableName(AType: TRttiType): string;
    function ExtractPrimaryKeyField(AType: TRttiType): TRttiField;
    function ExtractCompositeKeyField(AType: TRttiType): TRttiField;
    function FindFieldForProperty(AType: TRttiType; const APropName: string): TRttiField;

    function GetFieldColumnInfo(AField: TRttiField; AType: TRttiType; out AColumnName: string; out ASize: Integer; out AIsRequired: Boolean): Boolean;
    function IsFieldIgnored(AField: TRttiField; AType: TRttiType): Boolean;
    function IsAutoIncrementField(AField: TRttiField; AType: TRttiType): Boolean;
    function HasFieldAttribute(AField: TRttiField; AType: TRttiType; AAttributeClass: TClass): Boolean;
    function IsMappableField(AField: TRttiField; AType: TRttiType): Boolean;
    function ExtractSoftDeleteMeta(AType: TRttiType): TSoftDeleteMeta;
    function ExtractAuditEnabled(AType: TRttiType): Boolean;
    function ExtractProtectedFieldMeta(AField: TRttiField; AType: TRttiType;
      const APropMeta: TPropertyMeta; out AProtectedMeta: TProtectedFieldMeta): Boolean;
    function FieldToJSONName(const AFieldName: string): string;

  public
    class function Instance: TMetaDataManager;
    destructor Destroy; override;

    function GetMetaData(AClassType: TClass): TEntityMetaData; overload;
    function GetMetaData(AObject: TObject): TEntityMetaData; overload;
    function ResolveColumnName(AClassType: TClass; const AKeyOrProperty: string): string;

    /// <summary>
    /// Finds a mapped property by property or column name, ignoring case.
    /// Use it for names that come from outside the application: unlike
    /// ResolveColumnName, an unknown name is refused instead of returned as is.
    /// </summary>
    function TryFindProperty(AClassType: TClass; const AName: string; out APropMeta: TPropertyMeta): Boolean;

    function GetTableName(AObject: TObject): string; overload;
    function GetTableName(AClassType: TClass): string; overload;
    function GetPrimaryKeyField(AObject: TObject): TRttiField; overload;
    function GetPrimaryKeyField(AClassType: TClass): TRttiField; overload;
    function GetPrimaryKeyOffset(AClassType: TClass): Integer;
    function GetPrimaryKeyTypeKind(AClassType: TClass): TTypeKind;
    function GetColumnName(AObject: TObject; const APropertyName: string): string;

    function IsAutoIncrement(AObject: TObject): Boolean; overload;
    
    // Metodos de validacao depreciados - usar TValidationHelper
    // function AreRequiredFieldsValid(AObject: TObject): TValidate; deprecated 'Use TValidationHelper.ValidateRequiredFields';
    // function AreFieldsLengthsValid(AObject: TObject): TValidate; deprecated 'Use TValidationHelper.ValidateFieldLengths';

    procedure ClearCache;
    function GetCacheInfo: string;
  end;

implementation

type
  // Frees an object when the last reference ends.
  TObjectOwner = class(TInterfacedObject)
  private
    FObject: TObject;
  public
    constructor Create(AObject: TObject);
    destructor Destroy; override;
  end;

{ TObjectOwner }

constructor TObjectOwner.Create(AObject: TObject);
begin
  inherited Create;
  FObject := AObject;
end;

destructor TObjectOwner.Destroy;
begin
  FObject.Free;
  inherited;
end;

{ TMetaDataManager }

constructor TMetaDataManager.Create;
begin
  inherited;
  FMetaDataCache := TDictionary<TClass, TEntityMetaData>.Create;
end;

destructor TMetaDataManager.Destroy;
begin
  FMetaDataCache.Free;

  inherited;
end;

class function TMetaDataManager.Instance: TMetaDataManager;
begin
  if not Assigned(FInstance) then
  begin
    TMonitor.Enter(FLock);
    try
      if not Assigned(FInstance) then
      begin
        // First the context: the other threads test FInstance without the lock.
        FContext := TRttiContext.Create;
        FInstance := TMetaDataManager.Create;
      end;
    finally
      TMonitor.Exit(FLock);
    end;
  end;
  Result := FInstance;
end;

function TMetaDataManager.GetMetaData(AClassType: TClass): TEntityMetaData;
var
  LBuilt: TEntityMetaData;
begin
  TMonitor.Enter(FLock);
  try
    if FMetaDataCache.TryGetValue(AClassType, Result) then
      Exit;
  finally
    TMonitor.Exit(FLock);
  end;

  LBuilt := BuildMetaData(AClassType);

  TMonitor.Enter(FLock);
  try
    // Another thread may have built the same class meanwhile: its result is kept.
    if not FMetaDataCache.TryGetValue(AClassType, Result) then
    begin
      FMetaDataCache.Add(AClassType, LBuilt);
      Result := LBuilt;
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TMetaDataManager.GetMetaData(AObject: TObject): TEntityMetaData;
begin
  Result := GetMetaData(AObject.ClassType);
end;

function TMetaDataManager.BuildMetaData(AClassType: TClass): TEntityMetaData;
var
  LType: TRttiType;
  LField: TRttiField;
  LListAll, LListRequired, LListLength: TList<TPropertyMeta>;
  LListProtected: TList<TProtectedFieldMeta>;
  LPropMeta: TPropertyMeta;
  LProtectedMeta: TProtectedFieldMeta;
  LColName: string;
  LSize: Integer;
  LIsRequired: Boolean;
  LPropName: string;
begin
  Result := Default(TEntityMetaData);
  LType := FContext.GetType(AClassType);

  Result.TableName := ExtractTableName(LType);
  Result.ColumnMappings := TDictionary<string, string>.Create;
  Result.ColumnMappingsOwner := TObjectOwner.Create(Result.ColumnMappings);

  Result.PrimaryKeyField := ExtractPrimaryKeyField(LType);
  if Assigned(Result.PrimaryKeyField) then
  begin
    Result.PrimaryKeyOffset := Result.PrimaryKeyField.Offset;
    Result.PrimaryKeyTypeKind := Result.PrimaryKeyField.FieldType.TypeKind;
    Result.IsAutoIncrement := IsAutoIncrementField(Result.PrimaryKeyField, LType);
    GetFieldColumnInfo(Result.PrimaryKeyField, LType, Result.PrimaryKeyColumn, LSize, LIsRequired);
  end
  else
  begin
    Result.PrimaryKeyOffset := -1;
    Result.PrimaryKeyTypeKind := tkUnknown;
    Result.PrimaryKeyColumn := '';
    Result.IsAutoIncrement := False;
  end;

  Result.CompositeKeyField := ExtractCompositeKeyField(LType);
  Result.CompositeKeyColumn := '';
  Result.CompositeKeyOffset := -1;
  Result.CompositeKeyTypeKind := tkUnknown;
  if Assigned(Result.CompositeKeyField) then
  begin
    Result.CompositeKeyOffset := Result.CompositeKeyField.Offset;
    Result.CompositeKeyTypeKind := Result.CompositeKeyField.FieldType.TypeKind;
    GetFieldColumnInfo(Result.CompositeKeyField, LType, Result.CompositeKeyColumn, LSize, LIsRequired);
  end;

  // Extract SoftDelete metadata
  Result.SoftDelete := ExtractSoftDeleteMeta(LType);
  
  // Extract Audit metadata
  Result.AuditEnabled := ExtractAuditEnabled(LType);

  LListAll := TList<TPropertyMeta>.Create;
  LListRequired := TList<TPropertyMeta>.Create;
  LListLength := TList<TPropertyMeta>.Create;
  LListProtected := TList<TProtectedFieldMeta>.Create;
  try
    // IsMappableField raises for unsupported [Column] types; the metadata is not cached.
    for LField in LType.GetFields do
    begin
      if not LField.Name.StartsWith('F') then
        Continue;

      if IsFieldIgnored(LField, LType) then
        Continue;

      if not IsMappableField(LField, LType) then
        Continue;

      if GetFieldColumnInfo(LField, LType, LColName, LSize, LIsRequired) then
      begin
        LPropName := LField.Name.Substring(1);

        LPropMeta.RttiField := LField;
        LPropMeta.Offset := LField.Offset;
        LPropMeta.TypeKind := LField.FieldType.TypeKind;
        LPropMeta.ColumnName := LColName;
        LPropMeta.MaxLength := LSize;
        LPropMeta.IsRequired := LIsRequired;
        LPropMeta.NullIfZero := HasFieldAttribute(LField, LType, NullIfZeroAttribute);
        LPropMeta.IsCurrency := (LField.FieldType.TypeKind = tkFloat) and
          (GetTypeData(LField.FieldType.Handle)^.FloatType = ftCurr);

        LListAll.Add(LPropMeta);
        Result.ColumnMappings.Add(LPropName, LColName);

        if LIsRequired then
          LListRequired.Add(LPropMeta);

        if (LSize > 0) and (LField.FieldType.TypeKind in [tkString, tkLString, tkWString, tkUString]) then
          LListLength.Add(LPropMeta);

        if ExtractProtectedFieldMeta(LField, LType, LPropMeta, LProtectedMeta) then
          LListProtected.Add(LProtectedMeta);
      end;
    end;
    Result.AllProperties := LListAll.ToArray;
    Result.RequiredProperties := LListRequired.ToArray;
    Result.LengthProperties := LListLength.ToArray;
    Result.ProtectedFields := LListProtected.ToArray;
    Result.ResponseProtectionEnabled := LListProtected.Count > 0;
  finally
    LListAll.Free;
    LListRequired.Free;
    LListLength.Free;
    LListProtected.Free;
  end;
end;

function TMetaDataManager.FieldToJSONName(const AFieldName: string): string;
var
  LName: string;
  LFirstChar: Char;
begin
  LName := AFieldName;
  if LName.StartsWith('F') and (LName.Length > 1) then
    LName := LName.Substring(1);

  Result := LName;
  if Result.IsEmpty then
    Exit;

  LFirstChar := LowerCase(Result.Chars[0]).Chars[0];
  Result := Result.Remove(0, 1).Insert(0, LFirstChar);
end;

function TMetaDataManager.ExtractProtectedFieldMeta(AField: TRttiField;
  AType: TRttiType; const APropMeta: TPropertyMeta;
  out AProtectedMeta: TProtectedFieldMeta): Boolean;
var
  LAttribute: TCustomAttribute;
  LProtectedAttr: ProtectedFieldAttribute;
  LProperty: TRttiProperty;
  LPropName: string;
  LType: TRttiType;
begin
  Result := False;
  AProtectedMeta := Default(TProtectedFieldMeta);
  LProtectedAttr := nil;

  for LAttribute in AField.GetAttributes do
  begin
    if LAttribute is ProtectedFieldAttribute then
    begin
      LProtectedAttr := ProtectedFieldAttribute(LAttribute);
      Break;
    end;
  end;

  LPropName := AField.Name.Substring(1);
  // A subclass that declares the property again keeps the protection of the nearest
  // ancestor, unless it has its own.
  LType := AType;
  while Assigned(LType) and not Assigned(LProtectedAttr) do
  begin
    for LProperty in LType.GetDeclaredProperties do
    begin
      if not SameText(LProperty.Name, LPropName) then
        Continue;

      for LAttribute in LProperty.GetAttributes do
      begin
        if LAttribute is ProtectedFieldAttribute then
        begin
          LProtectedAttr := ProtectedFieldAttribute(LAttribute);
          Break;
        end;
      end;
    end;
    LType := LType.BaseType;
  end;

  if not Assigned(LProtectedAttr) then
    Exit;

  AProtectedMeta.RttiField := AField;
  AProtectedMeta.Offset := APropMeta.Offset;
  AProtectedMeta.TypeKind := APropMeta.TypeKind;
  AProtectedMeta.PropertyName := LPropName;
  AProtectedMeta.ColumnName := APropMeta.ColumnName;
  AProtectedMeta.JSONName := FieldToJSONName(AField.Name);
  AProtectedMeta.PrivilegeCode := LProtectedAttr.PrivilegeCode;
  AProtectedMeta.DenyStrategy := LProtectedAttr.DenyStrategy;
  AProtectedMeta.Category := LProtectedAttr.Category;
  AProtectedMeta.Purpose := LProtectedAttr.Purpose;
  AProtectedMeta.MaskValue := LProtectedAttr.MaskValue;
  Result := True;
end;

/// <summary>
/// Find the TRttiField corresponding to a property by name.
/// </summary>
function TMetaDataManager.FindFieldForProperty(AType: TRttiType; const APropName: string): TRttiField;
var
  LField: TRttiField;
  LExpectedFieldName: string;
begin
  Result := nil;
  LExpectedFieldName := 'F' + APropName;
  for LField in AType.GetFields do
  begin
    if SameText(LField.Name, LExpectedFieldName) then
      Exit(LField);
  end;
end;

/// <summary>
/// Retrieves column information from a TRttiField
/// Search for attributes in the corresponding property or in the field itself.
/// </summary>
function TMetaDataManager.GetFieldColumnInfo(AField: TRttiField; AType: TRttiType;
  out AColumnName: string; out ASize: Integer; out AIsRequired: Boolean): Boolean;
var
  LAttribute: TCustomAttribute;
  LColumnAttr: ColumnAttribute;
  LProperty: TRttiProperty;
  LPropName: string;
begin
  Result := True;
  LPropName := AField.Name.Substring(1);
  AColumnName := LPropName;
  ASize := 0;
  AIsRequired := False;

  for LAttribute in AField.GetAttributes do
  begin
    if LAttribute is ColumnAttribute then
    begin
      LColumnAttr := ColumnAttribute(LAttribute);
      AColumnName := LColumnAttr.ColumnName;
      ASize := LColumnAttr.Size;
      if not LColumnAttr.Nullable then
        AIsRequired := True;
      Exit;  // ColumnAttribute takes priority
    end;
  end;

  LProperty := AType.GetProperty(LPropName);
  if Assigned(LProperty) then
  begin
    for LAttribute in LProperty.GetAttributes do
    begin
      if LAttribute is ColumnAttribute then
      begin
        LColumnAttr := ColumnAttribute(LAttribute);
        AColumnName := LColumnAttr.ColumnName;
        ASize := LColumnAttr.Size;
        if not LColumnAttr.Nullable then
          AIsRequired := True;
      end
      else if LAttribute is IdAttribute then
      begin
        AIsRequired := False;
      end
      else if LAttribute is CompositeKeyAttribute then
      begin
        AIsRequired := True;
      end;
    end;
  end;
end;

function TMetaDataManager.ExtractTableName(AType: TRttiType): string;
var
  LAttribute: TCustomAttribute;
begin
  Result := '';
  for LAttribute in AType.GetAttributes do
  begin
    if LAttribute is EntityAttribute then
    begin
      Result := EntityAttribute(LAttribute).TableName;
      Break;
    end;
  end;
  if Result.IsEmpty then
    Result := AType.Name;
end;

/// <summary>
/// Extracts the Primary Key field based on the [Id] attribute.
/// Searches first in properties, then in fields for flexibility.
/// </summary>
function TMetaDataManager.ExtractPrimaryKeyField(AType: TRttiType): TRttiField;
var
  LProperty: TRttiProperty;
  LField: TRttiField;
  LAttribute: TCustomAttribute;
begin
  Result := nil;
  
  // First, search in properties (traditional approach)
  for LProperty in AType.GetProperties do
  begin
    for LAttribute in LProperty.GetAttributes do
    begin
      if LAttribute is IdAttribute then
      begin
        Result := FindFieldForProperty(AType, LProperty.Name);
        Exit;
      end;
    end;
  end;
  
  // If not found in properties, search directly in fields
  for LField in AType.GetFields do
  begin
    if not LField.Name.StartsWith('F') then
      Continue;
      
    for LAttribute in LField.GetAttributes do
    begin
      if LAttribute is IdAttribute then
      begin
        Result := LField;
        Exit;
      end;
    end;
  end;
end;

/// <summary>
/// Extracts the Composite Key field based on the [CompositeKey] attribute.
/// Searches first in properties, then in fields for flexibility.
/// </summary>
function TMetaDataManager.ExtractCompositeKeyField(AType: TRttiType): TRttiField;
var
  LProperty: TRttiProperty;
  LField: TRttiField;
  LAttribute: TCustomAttribute;
begin
  Result := nil;
  
  // First, search in properties
  for LProperty in AType.GetProperties do
  begin
    for LAttribute in LProperty.GetAttributes do
    begin
      if LAttribute is CompositeKeyAttribute then
      begin
        Result := FindFieldForProperty(AType, LProperty.Name);
        Exit;
      end;
    end;
  end;
  
  // If not found in properties, search directly in fields
  for LField in AType.GetFields do
  begin
    if not LField.Name.StartsWith('F') then
      Continue;
      
    for LAttribute in LField.GetAttributes do
    begin
      if LAttribute is CompositeKeyAttribute then
      begin
        Result := LField;
        Exit;
      end;
    end;
  end;
end;

function TMetaDataManager.ExtractSoftDeleteMeta(AType: TRttiType): TSoftDeleteMeta;
var
  LAttribute: TCustomAttribute;
  LSoftDelete: SoftDeleteAttribute;
  LField: TRttiField;
  LProp: TRttiProperty;
begin
  Result.Enabled := False;
  Result.FieldName := '';
  Result.DeleteValue := Null;
  Result.RestoreValue := Null;

  // 1. Check Class Attributes (Legacy/Explicit Field Name)
  for LAttribute in AType.GetAttributes do
  begin
    if LAttribute is SoftDeleteAttribute then
    begin
      LSoftDelete := SoftDeleteAttribute(LAttribute);
      // Validates if FieldName was provided since it's on the class
      if LSoftDelete.FieldName.IsEmpty then 
        Continue; 

      Result.Enabled := True;
      Result.FieldName := LSoftDelete.FieldName;
      Result.DeleteValue := LSoftDelete.DeleteValue;
      Result.RestoreValue := LSoftDelete.RestoreValue;
      
      LField := FindFieldForProperty(AType, LSoftDelete.FieldName);
      if Assigned(LField) then
      begin
        Result.Offset := LField.Offset;
        Result.TypeKind := LField.FieldType.TypeKind;
      end
      else
      begin
        Result.Offset := -1;
        Result.TypeKind := tkUnknown;
      end;
      Exit;
    end;
  end;

  // 2. Check Fields
  for LField in AType.GetFields do
  begin
    for LAttribute in LField.GetAttributes do
    begin
      if LAttribute is SoftDeleteAttribute then
      begin
        LSoftDelete := SoftDeleteAttribute(LAttribute);
        Result.Enabled := True;
        Result.FieldName := LField.Name; // Use field name directly
        // Remove 'F' prefix if it exists and looks like a field, for consistency with properties?
        // Actually, for internal use (Offset), Field Name doesn't matter much, 
        // but for logging/debugging it does. 
        // Let's keep the real field name.
        
        Result.DeleteValue := LSoftDelete.DeleteValue;
        Result.RestoreValue := LSoftDelete.RestoreValue;
        
        Result.Offset := LField.Offset;
        Result.TypeKind := LField.FieldType.TypeKind;
        Exit;
      end;
    end;
  end;

  // 3. Check Properties
  for LProp in AType.GetProperties do
  begin
    for LAttribute in LProp.GetAttributes do
    begin
      if LAttribute is SoftDeleteAttribute then
      begin
        LSoftDelete := SoftDeleteAttribute(LAttribute);
        Result.Enabled := True;
        Result.FieldName := LProp.Name;
        Result.DeleteValue := LSoftDelete.DeleteValue;
        Result.RestoreValue := LSoftDelete.RestoreValue;
        
        LField := FindFieldForProperty(AType, LProp.Name);
        if Assigned(LField) then
        begin
          Result.Offset := LField.Offset;
          Result.TypeKind := LField.FieldType.TypeKind;
        end
        else
        begin
           // If no backing field found (e.g. getter/setter methods only), 
           // we can't use FastRtti (Direct Memory Access).
           // Ideally we should warn or support fallback validation.
           Result.Offset := -1;
           Result.TypeKind := tkUnknown;
        end;
        Exit;
      end;
    end;
  end;
end;

function TMetaDataManager.ExtractAuditEnabled(AType: TRttiType): Boolean;
var
  LAttribute: TCustomAttribute;
begin
  Result := False;
  for LAttribute in AType.GetAttributes do
  begin
    if LAttribute is AuditAttribute then
    begin
      Exit(True);
    end;
  end;
end;

function TMetaDataManager.GetTableName(AObject: TObject): string;
begin
  Result := GetMetaData(AObject).TableName;
end;

function TMetaDataManager.GetTableName(AClassType: TClass): string;
begin
  Result := GetMetaData(AClassType).TableName;
end;

function TMetaDataManager.GetPrimaryKeyField(AObject: TObject): TRttiField;
begin
  Result := GetMetaData(AObject).PrimaryKeyField;
end;

function TMetaDataManager.GetPrimaryKeyField(AClassType: TClass): TRttiField;
begin
  Result := GetMetaData(AClassType).PrimaryKeyField;
end;

function TMetaDataManager.GetPrimaryKeyOffset(AClassType: TClass): Integer;
begin
  Result := GetMetaData(AClassType).PrimaryKeyOffset;
end;

function TMetaDataManager.GetPrimaryKeyTypeKind(AClassType: TClass): TTypeKind;
begin
  Result := GetMetaData(AClassType).PrimaryKeyTypeKind;
end;

function TMetaDataManager.GetColumnName(AObject: TObject; const APropertyName: string): string;
var
  LMetaData: TEntityMetaData;
begin
  LMetaData := GetMetaData(AObject);
  if not LMetaData.ColumnMappings.TryGetValue(APropertyName, Result) then
    Result := APropertyName;
end;

/// <summary>
/// Checks if a field or its corresponding property has the [Ignore] attribute.
/// </summary>
function TMetaDataManager.IsFieldIgnored(AField: TRttiField; AType: TRttiType): Boolean;
var
  LAttribute: TCustomAttribute;
  LProperty: TRttiProperty;
  LPropName: string;
begin
  Result := False;
  
  // Check attributes in the field itself.
  for LAttribute in AField.GetAttributes do
  begin
    if LAttribute is IgnoreAttribute then
      Exit(True);
  end;
  
  // Check attributes in the corresponding property.
  LPropName := AField.Name.Substring(1); // Remove 'F'
  LProperty := AType.GetProperty(LPropName);
  if Assigned(LProperty) then
  begin
    for LAttribute in LProperty.GetAttributes do
    begin
      if LAttribute is IgnoreAttribute then
        Exit(True);
    end;
  end;
end;

function TMetaDataManager.ResolveColumnName(AClassType: TClass; const AKeyOrProperty: string): string;
var
  LMetaData: TEntityMetaData;
begin
  LMetaData := GetMetaData(AClassType);

  if SameText(AKeyOrProperty, TReservedVocabulary.KEY) then
  begin
    Result := LMetaData.PrimaryKeyColumn;
    if Result.IsEmpty then
      raise EBridgeMetaDataError.CreateFmt(TMetaDataConsts.TAG_ID_MISSING,
        [TReservedVocabulary.KEY, AClassType.ClassName]);
    Exit;
  end;

  if SameText(AKeyOrProperty, TReservedVocabulary.COMPOSITE_KEY) then
  begin
    Result := LMetaData.CompositeKeyColumn;
    if Result.IsEmpty then
      raise EBridgeMetaDataError.CreateFmt(TMetaDataConsts.TAG_COMPOSITE_KEY_MISSING,
        [TReservedVocabulary.COMPOSITE_KEY, AClassType.ClassName]);
    Exit;
  end;

  if not LMetaData.ColumnMappings.TryGetValue(AKeyOrProperty, Result) then
    Result := AKeyOrProperty;
end;

function TMetaDataManager.TryFindProperty(AClassType: TClass; const AName: string;
  out APropMeta: TPropertyMeta): Boolean;
var
  LMetaData: TEntityMetaData;
  LPropMeta: TPropertyMeta;
begin
  Result := False;
  APropMeta := Default(TPropertyMeta);
  LMetaData := GetMetaData(AClassType);

  // The property name wins over a column of the same name, as in ResolveColumnName.
  for LPropMeta in LMetaData.AllProperties do
  begin
    if SameText(LPropMeta.RttiField.Name.Substring(1), AName) then
    begin
      APropMeta := LPropMeta;
      Exit(True);
    end;
  end;

  for LPropMeta in LMetaData.AllProperties do
  begin
    if SameText(LPropMeta.ColumnName, AName) then
    begin
      APropMeta := LPropMeta;
      Exit(True);
    end;
  end;
end;

/// <summary>
/// Checks if a field has an [Id] attribute with AutoIncrement.
/// </summary>
function TMetaDataManager.IsAutoIncrementField(AField: TRttiField; AType: TRttiType): Boolean;
var
  LAttribute: TCustomAttribute;
  LProperty: TRttiProperty;
  LPropName: string;
begin
  Result := False;
  
  // Check the corresponding property (where the [Id] is usually located).
  LPropName := AField.Name.Substring(1); // Remove 'F'
  LProperty := AType.GetProperty(LPropName);
  if Assigned(LProperty) then
  begin
    for LAttribute in LProperty.GetAttributes do
    begin
      if LAttribute is IdAttribute then
        Exit(IdAttribute(LAttribute).AutoIncrement);
    end;
  end;
  
  for LAttribute in AField.GetAttributes do
  begin
    if LAttribute is IdAttribute then
      Exit(IdAttribute(LAttribute).AutoIncrement);
  end;
end;

function TMetaDataManager.IsAutoIncrement(AObject: TObject): Boolean;
begin
  if not Assigned(AObject) then
    raise EBridgeMetaDataError.Create(TMetaDataConsts.NULL_OBJECT);
  Result := GetMetaData(AObject).IsAutoIncrement;
end;

/// <summary>
/// Checks if the field or its corresponding property has an attribute of the given class.
/// </summary>
function TMetaDataManager.HasFieldAttribute(AField: TRttiField; AType: TRttiType;
  AAttributeClass: TClass): Boolean;
var
  LAttribute: TCustomAttribute;
  LProperty: TRttiProperty;
begin
  for LAttribute in AField.GetAttributes do
    if LAttribute is AAttributeClass then
      Exit(True);

  LProperty := AType.GetProperty(AField.Name.Substring(1));
  if Assigned(LProperty) then
    for LAttribute in LProperty.GetAttributes do
      if LAttribute is AAttributeClass then
        Exit(True);

  Result := False;
end;

/// <summary>
/// Decides whether a field becomes a column. Only types whose memory layout matches
/// the TFastField accessors are accepted: Integer/Cardinal (4 bytes), Int64, Double
/// (also TDateTime, TDate, TTime), Currency, Boolean, string (UnicodeString) and Variant.
/// A field with [Column] and any other type raises: it used to be skipped silently
/// (Variant) or written with a setter of the wrong size (Byte, Char, AnsiString,
/// Single, enumerations...). [NullIfZero] is only accepted on Integer and Int64.
/// </summary>
function TMetaDataManager.IsMappableField(AField: TRttiField; AType: TRttiType): Boolean;
var
  LFieldType: TRttiType;
  LSupported: Boolean;
  LIsInteger: Boolean;
  LTypeName: string;
begin
  LFieldType := AField.FieldType;
  LSupported := False;
  LIsInteger := False;
  if Assigned(LFieldType) then
  begin
    LTypeName := LFieldType.Name;
    case LFieldType.TypeKind of
      tkInteger:
        LIsInteger := GetTypeData(LFieldType.Handle)^.OrdType in [otSLong, otULong];
      tkInt64:
        LIsInteger := True;
      tkUString, tkVariant:
        LSupported := True;
      tkFloat:
        // Currency is accepted and flagged (TPropertyMeta.IsCurrency); Single, Extended
        // and Comp have no accessor of their size.
        LSupported := GetTypeData(LFieldType.Handle)^.FloatType in [ftDouble, ftCurr];
      tkEnumeration:
        LSupported := LFieldType.Handle = TypeInfo(Boolean);
    end;
    LSupported := LSupported or LIsInteger;
  end
  else
    LTypeName := '(unknown)';

  if (not LIsInteger) and HasFieldAttribute(AField, AType, NullIfZeroAttribute) then
    raise EBridgeMetaDataError.CreateFmt(TMetaDataConsts.UNSUPPORTED_NULL_IF_ZERO, [AType.Name, AField.Name, LTypeName]);

  if LSupported then
    // A Variant without [Column] stays internal state, as before this check existed.
    Exit((LFieldType.TypeKind <> tkVariant) or HasFieldAttribute(AField, AType, ColumnAttribute));

  if HasFieldAttribute(AField, AType, ColumnAttribute) then
    raise EBridgeMetaDataError.CreateFmt(TMetaDataConsts.UNSUPPORTED_COLUMN_TYPE, [AType.Name, AField.Name, LTypeName]);

  // Fields mapped only by naming convention are skipped: writing them with a
  // mismatched setter would corrupt the object.
  Result := False;
end;

procedure TMetaDataManager.ClearCache;
begin
  TMonitor.Enter(FLock);
  try
    // Who is using a copy of the metadata keeps its ColumnMappings.
    FMetaDataCache.Clear;
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TMetaDataManager.GetCacheInfo: string;
begin
  TMonitor.Enter(FLock);
  try
    Result := Format(TMetaDataConsts.CACHE_INFO, [FMetaDataCache.Count]);
  finally
    TMonitor.Exit(FLock);
  end;
end;


{ TMetaDataHelper }

function TMetaDataHelper.Column(const APropertyName: string): string;
begin
  Result := TMetaDataUtils.ColumnOf(Self.ClassType, APropertyName);
end;

function TMetaDataHelper.ApplySoftDelete: Boolean;
var
  LMetaData: TEntityMetaData;
begin
  Result := False;
  LMetaData := TMetaDataManager.Instance.GetMetaData(Self);
  
  if LMetaData.SoftDelete.Enabled then
  begin
    if LMetaData.SoftDelete.Offset >= 0 then
    begin
      // Fast Path
      TFastField.SetByTypeKind(Self, LMetaData.SoftDelete.Offset, 
        LMetaData.SoftDelete.TypeKind, LMetaData.SoftDelete.DeleteValue);
      Result := True;
    end
    else
    begin
      // Fallback Path (Context RTTI - slower but safe if field lookup failed)
      // Implementation omitted for brevity/optimization focus. 
      // If setup correctly, Offset should always be >= 0.
      raise EBridgeMetaDataError.CreateFmt('SoftDelete field "%s" not found for optimization.', 
        [LMetaData.SoftDelete.FieldName]);
    end;
  end;
end;


function TMetaDataHelper.ApplyRestore: Boolean;
var
  LMetaData: TEntityMetaData;
  LValue: Variant;
begin
  Result := False;
  LMetaData := TMetaDataManager.Instance.GetMetaData(Self);
  
  if LMetaData.SoftDelete.Enabled then
  begin
    if LMetaData.SoftDelete.Offset >= 0 then
    begin
      // Fast Path
      LValue := LMetaData.SoftDelete.RestoreValue;
      // Without a restore value, a number or Boolean goes back to zero: it cannot
      // hold Null.
      if VarIsNull(LValue) and
         (LMetaData.SoftDelete.TypeKind in [tkInteger, tkInt64, tkFloat, tkEnumeration]) then
        LValue := 0;
      TFastField.SetByTypeKind(Self, LMetaData.SoftDelete.Offset, 
        LMetaData.SoftDelete.TypeKind, LValue);
      Result := True;
    end
    else
    begin
      // Fallback Path (Context RTTI - slower but safe if field lookup failed)
      // Implementation omitted for brevity/optimization focus. 
      // If setup correctly, Offset should always be >= 0.
      raise EBridgeMetaDataError.CreateFmt('SoftDelete field "%s" not found for Restore.', 
        [LMetaData.SoftDelete.FieldName]);
    end;
  end;
end;

{ TMetaDataUtils }

{$HINTS OFF}
class function TMetaDataUtils.NameOf(AClass: TClass; const APropName: string): string;
var
  LType: TRttiType;
  LProp: TRttiProperty;
begin
  Result := APropName;

  {$IFDEF DEBUG}
  if (not APropName.IsEmpty) and (APropName.Chars[0] = '{') then
    Exit;

  LType := TMetaDataManager.Instance.FContext.GetType(AClass);

  if Assigned(LType) then
  begin
    LProp := LType.GetProperty(APropName);
    if not Assigned(LProp) then
      raise EBridgeMetaDataError.CreateFmt(
        'ERRO DE DESENVOLVIMENTO: A propriedade "%s" nao existe na classe "%s".',
        [APropName, AClass.ClassName]);
  end;
  {$ENDIF}
end;
{$HINTS ON}

class function TMetaDataUtils.NameOf<T>(const APropName: string): string;
begin
  Result := NameOf(T, APropName);
end;

class function TMetaDataUtils.ColumnOf(AClass: TClass; const APropName: string): string;
begin
  Result := TMetaDataManager.Instance.ResolveColumnName(AClass, NameOf(AClass, APropName));
end;

class function TMetaDataUtils.ColumnOf<T>(const APropName: string): string;
begin
  Result := ColumnOf(T, APropName);
end;

initialization
  TMetaDataManager.FLock := TObject.Create;

finalization
  if Assigned(TMetaDataManager.FInstance) then
  begin
    TMetaDataManager.FInstance.Free;
    TMetaDataManager.FInstance := nil;
  end;
  TMetaDataManager.FContext.Free;
  FreeAndNil(TMetaDataManager.FLock);

end.
