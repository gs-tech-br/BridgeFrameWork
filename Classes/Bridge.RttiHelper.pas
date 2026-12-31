unit Bridge.RttiHelper;

interface

uses
  System.Rtti,
  System.TypInfo,
  System.SysUtils,
  System.Variants,
  System.Generics.Collections;

type
  /// <summary>
  /// Helper class for RTTI operations.
  /// Provides methods for dynamic constructor invocation and type inspection.
  /// </summary>
  TRttiHelper = class
  private
    class var FContext: TRttiContext;
    class var FInitialized: Boolean;

    class procedure EnsureInitialized;
    class function AcceptsParams(AMethod: TRttiMethod; const AParams: TArray<TValue>): Boolean;
  public
    class destructor Destroy;

    /// <summary>
    /// Invokes a constructor with the specified parameters. Among overloads with
    /// the same number of parameters, the first one that accepts the values is used.
    /// </summary>
    /// <param name="AClass">Class to instantiate</param>
    /// <param name="AParams">Constructor parameters as TValue array</param>
    /// <returns>New instance of the class</returns>
    class function InvokeConstructor(AClass: TClass; const AParams: array of TValue): TObject; overload;

    /// <summary>
    /// Invokes a parameterless constructor.
    /// </summary>
    /// <param name="AClass">Class to instantiate</param>
    /// <returns>New instance of the class</returns>
    class function InvokeConstructor(AClass: TClass): TObject; overload;

    /// <summary>
    /// Invokes a constructor with a single interface parameter.
    /// </summary>
    /// <param name="AClass">Class to instantiate</param>
    /// <param name="AInterface">Interface to pass to constructor</param>
    /// <param name="AInterfaceType">TypeInfo of the interface</param>
    /// <returns>New instance of the class</returns>
    class function InvokeConstructorWithInterface(AClass: TClass; const AInterface: IInterface; AInterfaceType: PTypeInfo): TObject;

    /// <summary>
    /// Finds a constructor that accepts the specified parameter types.
    /// </summary>
    /// <param name="AClass">Class to search</param>
    /// <param name="AParamTypes">Array of TypeInfo for expected parameters</param>
    /// <returns>TRttiMethod if found, nil otherwise</returns>
    class function FindConstructor(AClass: TClass; const AParamTypes: array of PTypeInfo): TRttiMethod;

    /// <summary>
    /// Checks if a class has a constructor with the specified parameter types.
    /// </summary>
    class function HasConstructor(AClass: TClass; const AParamTypes: array of PTypeInfo): Boolean;

    /// <summary>
    /// Gets all public properties of a class.
    /// </summary>
    class function GetProperties(AClass: TClass): TArray<TRttiProperty>;

    /// <summary>
    /// Gets a property by name.
    /// </summary>
    class function GetProperty(AClass: TClass; const APropertyName: string): TRttiProperty;

    /// <summary>
    /// Sets a property value by name.
    /// </summary>
    class procedure SetPropertyValue(AObject: TObject; const APropertyName: string; const AValue: TValue);

    /// <summary>
    /// Gets a property value by name.
    /// </summary>
    class function GetPropertyValue(AObject: TObject; const APropertyName: string): TValue;

    /// <summary>
    /// Checks if an object implements a specific interface.
    /// </summary>
    class function ImplementsInterface(AObject: TObject; const AIID: TGUID): Boolean;

    /// <summary>
    /// Gets the RTTI context (shared instance).
    /// </summary>
    class property Context: TRttiContext read FContext;
  end;

implementation

{ TRttiHelper }

class destructor TRttiHelper.Destroy;
begin
  if FInitialized then
    FContext.Free;
end;

class procedure TRttiHelper.EnsureInitialized;
begin
  if not FInitialized then
  begin
    FContext := TRttiContext.Create;
    FInitialized := True;
  end;
end;

class function TRttiHelper.InvokeConstructor(AClass: TClass): TObject;
begin
  Result := InvokeConstructor(AClass, []);
end;

class function TRttiHelper.AcceptsParams(AMethod: TRttiMethod; const AParams: TArray<TValue>): Boolean;
var
  LParams: TArray<TRttiParameter>;
  LValue: TValue;
  I: Integer;
begin
  LParams := AMethod.GetParameters;
  Result := Length(LParams) = Length(AParams);
  for I := 0 to High(LParams) do
  begin
    if not Result then
      Exit;
    // An untyped parameter has no type to compare.
    if Assigned(LParams[I].ParamType) then
      Result := AParams[I].TryCast(LParams[I].ParamType.Handle, LValue);
  end;
end;

class function TRttiHelper.InvokeConstructor(AClass: TClass; const AParams: array of TValue): TObject;
var
  LType: TRttiType;
  LMethod: TRttiMethod;
  LSameCount: TRttiMethod;
  LParams: TArray<TValue>;
  I: Integer;
begin
  EnsureInitialized;

  LType := FContext.GetType(AClass);
  if LType = nil then
    raise Exception.CreateFmt('RTTI not available for class %s', [AClass.ClassName]);

  // Convert open array to dynamic array
  SetLength(LParams, Length(AParams));
  for I := 0 to High(AParams) do
    LParams[I] := AParams[I];

  // Find matching constructor
  LSameCount := nil;
  for LMethod in LType.GetMethods('Create') do
  begin
    if not LMethod.IsConstructor or (Length(LMethod.GetParameters) <> Length(LParams)) then
      Continue;

    if AcceptsParams(LMethod, LParams) then
      Exit(LMethod.Invoke(AClass, LParams).AsObject);

    if not Assigned(LSameCount) then
      LSameCount := LMethod;
  end;

  // Wrong types: Invoke raises EInvalidCast.
  if Assigned(LSameCount) then
    Exit(LSameCount.Invoke(AClass, LParams).AsObject);

  raise Exception.CreateFmt('No matching constructor found for class %s with %d parameters',
    [AClass.ClassName, Length(LParams)]);
end;

class function TRttiHelper.InvokeConstructorWithInterface(AClass: TClass;
  const AInterface: IInterface; AInterfaceType: PTypeInfo): TObject;
var
  LType: TRttiType;
  LMethod: TRttiMethod;
  LTyped: IInterface;
  LValue: TValue;
begin
  EnsureInitialized;

  LType := FContext.GetType(AClass);
  if LType = nil then
    raise Exception.CreateFmt('RTTI not available for class %s', [AClass.ClassName]);

  for LMethod in LType.GetMethods('Create') do
  begin
    if LMethod.IsConstructor and (Length(LMethod.GetParameters) = 1) then
    begin
      if LMethod.GetParameters[0].ParamType.Handle = AInterfaceType then
      begin
        // Invoke does not convert IInterface into the parameter type, so the value
        // must already be a reference to AInterfaceType.
        LTyped := nil;
        if Assigned(AInterface) and
           (not Supports(AInterface, GetTypeData(AInterfaceType)^.GUID, LTyped)) then
          raise EInvalidCast.CreateFmt('The object does not implement %s', [string(AInterfaceType.Name)]);

        TValue.Make(@LTyped, AInterfaceType, LValue);
        Result := LMethod.Invoke(AClass, [LValue]).AsObject;
        Exit;
      end;
    end;
  end;

  raise Exception.CreateFmt('No constructor found for class %s accepting interface %s',
    [AClass.ClassName, AInterfaceType.Name]);
end;

class function TRttiHelper.FindConstructor(AClass: TClass;
  const AParamTypes: array of PTypeInfo): TRttiMethod;
var
  LType: TRttiType;
  LMethod: TRttiMethod;
  LParams: TArray<TRttiParameter>;
  I: Integer;
  LMatch: Boolean;
begin
  EnsureInitialized;
  Result := nil;

  LType := FContext.GetType(AClass);
  if LType = nil then
    Exit;

  for LMethod in LType.GetMethods('Create') do
  begin
    if not LMethod.IsConstructor then
      Continue;

    LParams := LMethod.GetParameters;
    if Length(LParams) <> Length(AParamTypes) then
      Continue;

    LMatch := True;
    for I := 0 to High(AParamTypes) do
    begin
      if LParams[I].ParamType.Handle <> AParamTypes[I] then
      begin
        LMatch := False;
        Break;
      end;
    end;

    if LMatch then
      Exit(LMethod);
  end;
end;

class function TRttiHelper.HasConstructor(AClass: TClass;
  const AParamTypes: array of PTypeInfo): Boolean;
begin
  Result := FindConstructor(AClass, AParamTypes) <> nil;
end;

class function TRttiHelper.GetProperties(AClass: TClass): TArray<TRttiProperty>;
var
  LType: TRttiType;
begin
  EnsureInitialized;

  LType := FContext.GetType(AClass);
  if LType <> nil then
    Result := LType.GetProperties
  else
    SetLength(Result, 0);
end;

class function TRttiHelper.GetProperty(AClass: TClass;
  const APropertyName: string): TRttiProperty;
var
  LType: TRttiType;
begin
  EnsureInitialized;
  Result := nil;

  LType := FContext.GetType(AClass);
  if LType <> nil then
    Result := LType.GetProperty(APropertyName);
end;

class procedure TRttiHelper.SetPropertyValue(AObject: TObject;
  const APropertyName: string; const AValue: TValue);
var
  LProp: TRttiProperty;
begin
  LProp := GetProperty(AObject.ClassType, APropertyName);
  if LProp <> nil then
    LProp.SetValue(AObject, AValue)
  else
    raise Exception.CreateFmt('Property %s not found in class %s',
      [APropertyName, AObject.ClassName]);
end;

class function TRttiHelper.GetPropertyValue(AObject: TObject;
  const APropertyName: string): TValue;
var
  LProp: TRttiProperty;
begin
  LProp := GetProperty(AObject.ClassType, APropertyName);
  if LProp <> nil then
    Result := LProp.GetValue(AObject)
  else
    raise Exception.CreateFmt('Property %s not found in class %s',
      [APropertyName, AObject.ClassName]);
end;

class function TRttiHelper.ImplementsInterface(AObject: TObject;
  const AIID: TGUID): Boolean;
var
  LIntf: IInterface;
begin
  Result := Supports(AObject, AIID, LIntf);
end;

end.
