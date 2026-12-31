unit Bridge.Tests.Json;

// Entity <-> JSON in TBridgeNeon: names, types, nulls, [Ignore], [JsonIgnore],
// [ProtectedField] and relations. [NullIfZero] is in Bridge.Tests.ColumnTypes.

interface

uses
  System.JSON,
  System.Generics.Collections,
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes,
  Bridge.ResponseProtection;

type
  [Entity('JSON_ITEM')]
  TJsonItem = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('BIG_NUMBER')]
    FBigNumber: Int64;
    [Column('NAME')]
    FName: string;
    [Column('PRICE')]
    FPrice: Double;
    [Column('TOTAL')]
    FTotal: Currency;
    [Column('ACTIVE')]
    FActive: Boolean;
    [Column('CREATED_AT')]
    FCreatedAt: TDateTime;
    [Column('EXTRA')]
    FExtra: Variant;
  public
    property Id: Integer read FId write FId;
    property BigNumber: Int64 read FBigNumber write FBigNumber;
    property Name: string read FName write FName;
    property Price: Double read FPrice write FPrice;
    property Total: Currency read FTotal write FTotal;
    property Active: Boolean read FActive write FActive;
    property CreatedAt: TDateTime read FCreatedAt write FCreatedAt;
    property Extra: Variant read FExtra write FExtra;
  end;

  [Entity('JSON_HIDDEN')]
  TJsonHidden = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('BOTH')]
    [JsonIgnore]
    FBoth: string;
    // Accepted from the client, never shown.
    [Column('PASSWORD')]
    [JsonIgnore(True, False)]
    FPassword: string;
    // Shown, never accepted from the client.
    [Column('STATUS')]
    [JsonIgnore(False, True)]
    FStatus: string;
    [Column('TOKEN')]
    FToken: string;
    [Ignore]
    FInternal: string;
  public
    property Id: Integer read FId write FId;
    property Both: string read FBoth write FBoth;
    property Password: string read FPassword write FPassword;
    property Status: string read FStatus write FStatus;
    [JsonIgnore]
    property Token: string read FToken write FToken;
    property Internal: string read FInternal write FInternal;
  end;

  [Entity('JSON_PROTECTED')]
  TJsonProtected = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('REMOVED')]
    [ProtectedField('json.view')]
    FRemoved: string;
    [Column('EMPTIED')]
    [ProtectedField('json.view', pfNull)]
    FEmptied: string;
    [Column('MASKED')]
    [ProtectedField('json.view', pfMask, '', '', '###')]
    FMasked: string;
    [Column('ON_PROPERTY')]
    FOnProperty: string;
  public
    property Id: Integer read FId write FId;
    property Removed: string read FRemoved write FRemoved;
    property Emptied: string read FEmptied write FEmptied;
    property Masked: string read FMasked write FMasked;
    [ProtectedField('json.view')]
    property OnProperty: string read FOnProperty write FOnProperty;
  end;

  TJsonChild = class;

  [Entity('JSON_PARENT')]
  TJsonParent = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [HasMany('ID_PARENT')]
    FChildren: TObjectList<TJsonChild>;
  public
    constructor Create;
    destructor Destroy; override;
    property Id: Integer read FId write FId;
    property Children: TObjectList<TJsonChild> read FChildren;
  end;

  [Entity('JSON_CHILD')]
  TJsonChild = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [BelongsTo('ID_PARENT')]
    FParent: TJsonParent;
  public
    property Id: Integer read FId write FId;
    property Parent: TJsonParent read FParent write FParent;
  end;

  [TestFixture]
  TJsonTypeTests = class
  private
    FItem: TJsonItem;
    procedure ReadInto(const AJSON: string);
    procedure CheckReadRefused(const AJSON: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Write_UsesCamelCaseAndTypes;
    [Test]
    procedure Write_Text_IsEscaped;
    [Test]
    procedure Write_NullVariant_IsLeftOut;
    [Test]
    procedure Write_NilObject_IsAnEmptyObject;
    [Test]
    procedure Write_List_KeepsTheOrder;

    [Test]
    procedure RoundTrip_KeepsEveryValue;
    [Test]
    procedure Read_MissingAndUnknownNames_AreSkipped;
    [Test]
    procedure Read_NullIntoNewEntity_LeavesItEmpty;
    [Test]
    procedure Read_NullIntoVariant_IsNull;
    [Test]
    procedure Read_WrongType_Raises;
    [Test]
    procedure Read_NewInstance_IsFilled;
  end;

  [TestFixture]
  [Category('Security')]
  TJsonHiddenTests = class
  private
    procedure Allow(const APrivilege: string);
    function WriteProtected: TJSONObject;
  public
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Ignored_AreNotWritten;
    [Test]
    procedure Ignored_AreNotRead;
    [Test]
    procedure IsFieldSerialized_FollowsTheAttributes;

    [Test]
    procedure Protected_WithoutSubject_IsDenied;
    [Test]
    procedure Protected_WithOtherPrivilege_IsDenied;
    [Test]
    [TestCase('Exact', 'json.view')]
    [TestCase('OtherCase', ' JSON.View ')]
    [TestCase('All', '*')]
    procedure Protected_WithPrivilege_IsShown(const APrivilege: string);
    [Test]
    procedure Protected_InList_IsDeniedInEveryRow;
  end;

  [TestFixture]
  TJsonRelationTests = class
  public
    [Test]
    procedure Cycle_StopsAtTheFirstLevel;
    [Test]
    procedure NilRelation_IsLeftOut;
  end;

implementation

uses
  System.SysUtils,
  System.Rtti,
  System.Variants,
  System.DateUtils,
  Bridge.Neon.Config;

type
  TFixedResolver = class(TInterfacedObject, IBridgePrivilegeResolver)
  private
    FPrivilege: string;
  public
    constructor Create(const APrivilege: string);
    function GetPrivileges(ASubject: TBridgePrivilegeSubject): TArray<string>;
  end;

{ TFixedResolver }

constructor TFixedResolver.Create(const APrivilege: string);
begin
  inherited Create;
  FPrivilege := APrivilege;
end;

function TFixedResolver.GetPrivileges(ASubject: TBridgePrivilegeSubject): TArray<string>;
begin
  Result := [FPrivilege];
end;

function Has(AJSON: TJSONObject; const AName: string): Boolean;
begin
  Result := Assigned(AJSON.GetValue(AName));
end;

// Assert.AreEqual ignores the case of strings by default.
procedure CheckText(const AExpected, AActual: string; const AMessage: string = '');
begin
  Assert.AreEqual(AExpected, AActual, False, AMessage);
end;

{ TJsonParent }

constructor TJsonParent.Create;
begin
  inherited Create;
  FChildren := TObjectList<TJsonChild>.Create(True);
end;

destructor TJsonParent.Destroy;
begin
  FChildren.Free;
  inherited;
end;

{ TJsonTypeTests }

procedure TJsonTypeTests.Setup;
begin
  FItem := TJsonItem.Create;
end;

procedure TJsonTypeTests.TearDown;
begin
  FItem.Free;
end;

procedure TJsonTypeTests.ReadInto(const AJSON: string);
var
  LJSON: TJSONValue;
begin
  LJSON := TJSONObject.ParseJSONValue(AJSON);
  try
    Assert.IsTrue(Assigned(LJSON), 'invalid JSON in the test: ' + AJSON);
    TBridgeNeon.JSONToObject(FItem, LJSON);
  finally
    LJSON.Free;
  end;
end;

procedure TJsonTypeTests.CheckReadRefused(const AJSON: string);
begin
  Assert.WillRaiseAny(
    procedure
    begin
      ReadInto(AJSON);
    end, AJSON);
end;

procedure TJsonTypeTests.Write_UsesCamelCaseAndTypes;
var
  LJSON: TJSONObject;
begin
  FItem.Id := 3;
  FItem.BigNumber := 5000000000;
  FItem.Name := 'Bolt';
  FItem.Price := 1.5;
  FItem.Total := 10.25;
  FItem.Active := True;
  FItem.Extra := 'x';

  LJSON := TBridgeNeon.ObjectToJSONObject(FItem);
  try
    Assert.AreEqual(8, LJSON.Count);
    CheckText('3', LJSON.GetValue('id').ToJSON);
    CheckText('5000000000', LJSON.GetValue('bigNumber').ToJSON);
    CheckText('"Bolt"', LJSON.GetValue('name').ToJSON);
    CheckText('1.5', LJSON.GetValue('price').ToJSON);
    CheckText('10.25', LJSON.GetValue('total').ToJSON);
    CheckText('true', LJSON.GetValue('active').ToJSON);
    CheckText('"x"', LJSON.GetValue('extra').ToJSON);
    Assert.IsTrue(LJSON.GetValue('createdAt') is TJSONString, 'createdAt');
  finally
    LJSON.Free;
  end;
end;

procedure TJsonTypeTests.Write_Text_IsEscaped;
var
  LText: string;
  LJSON: TJSONValue;
begin
  FItem.Name := 'a "b" \ </script>' + #13#10 + #$00E7;
  LText := TBridgeNeon.ObjectToJSONString(FItem);
  LJSON := TJSONObject.ParseJSONValue(LText);
  try
    Assert.IsTrue(LJSON is TJSONObject, LText);
    CheckText(FItem.Name, TJSONObject(LJSON).GetValue('name').Value);
  finally
    LJSON.Free;
  end;
end;

procedure TJsonTypeTests.Write_NullVariant_IsLeftOut;
var
  LJSON: TJSONObject;
begin
  FItem.Extra := Null;
  LJSON := TBridgeNeon.ObjectToJSONObject(FItem);
  try
    // Unlike [NullIfZero], which writes null.
    Assert.IsFalse(Has(LJSON, 'extra'), LJSON.ToJSON);
  finally
    LJSON.Free;
  end;
end;

procedure TJsonTypeTests.Write_NilObject_IsAnEmptyObject;
var
  LJSON: TJSONObject;
begin
  LJSON := TBridgeNeon.ObjectToJSONObject(nil);
  try
    Assert.IsTrue(Assigned(LJSON));
    Assert.AreEqual(0, LJSON.Count);
  finally
    LJSON.Free;
  end;
end;

procedure TJsonTypeTests.Write_List_KeepsTheOrder;
var
  LList: TObjectList<TJsonItem>;
  LArray: TJSONArray;
  I: Integer;
begin
  LList := TObjectList<TJsonItem>.Create(True);
  try
    CheckText('[]', TBridgeNeon.ListToJSONString<TJsonItem>(LList), 'empty');
    CheckText('[]', TBridgeNeon.ListToJSONString<TJsonItem>(nil), 'nil');

    for I := 1 to 3 do
    begin
      LList.Add(TJsonItem.Create);
      LList.Last.Id := I;
    end;
    LArray := TBridgeNeon.ListToJSONArray<TJsonItem>(LList);
    try
      Assert.AreEqual(3, LArray.Count);
      for I := 0 to 2 do
        CheckText(IntToStr(I + 1), (LArray.Items[I] as TJSONObject).GetValue('id').ToJSON);
    finally
      LArray.Free;
    end;
  finally
    LList.Free;
  end;
end;

procedure TJsonTypeTests.RoundTrip_KeepsEveryValue;
var
  LJSON: TJSONObject;
  LCopy: TJsonItem;
begin
  FItem.Id := MaxInt;
  FItem.BigNumber := High(Int64);
  FItem.Name := 'Bolt';
  FItem.Price := -0.125;
  FItem.Total := 12345678.1234;
  FItem.Active := True;
  FItem.CreatedAt := EncodeDateTime(2026, 12, 31, 23, 59, 58, 0);
  FItem.Extra := 'text';

  LJSON := TBridgeNeon.ObjectToJSONObject(FItem);
  LCopy := TJsonItem.Create;
  try
    TBridgeNeon.JSONToObject(LCopy, LJSON);
    Assert.AreEqual(FItem.Id, LCopy.Id);
    Assert.IsTrue(FItem.BigNumber = LCopy.BigNumber, 'Int64');
    CheckText(FItem.Name, LCopy.Name);
    Assert.IsTrue(FItem.Price = LCopy.Price, 'Double');
    Assert.IsTrue(FItem.Total = LCopy.Total, 'Currency');
    Assert.IsTrue(LCopy.Active, 'Boolean');
    Assert.IsTrue(SameDateTime(FItem.CreatedAt, LCopy.CreatedAt), 'TDateTime');
    CheckText('text', VarToStr(LCopy.Extra));
  finally
    LCopy.Free;
    LJSON.Free;
  end;
end;

procedure TJsonTypeTests.Read_MissingAndUnknownNames_AreSkipped;
begin
  FItem.Id := 5;
  FItem.Name := 'old';
  ReadInto('{"name":"new","color":"red","NAME":"other case","FName":"field"}');
  CheckText('new', FItem.Name);
  Assert.AreEqual(5, FItem.Id, 'missing name keeps the value');
end;

procedure TJsonTypeTests.Read_NullIntoNewEntity_LeavesItEmpty;
begin
  ReadInto('{"id":null,"bigNumber":null,"name":null,"price":null,"total":null,"active":null,"createdAt":null}');
  Assert.AreEqual(0, FItem.Id);
  Assert.IsTrue(FItem.BigNumber = 0, 'Int64');
  CheckText('', FItem.Name);
  Assert.IsTrue(FItem.Price = 0, 'Double');
  Assert.IsTrue(FItem.Total = 0, 'Currency');
  Assert.IsFalse(FItem.Active);
  Assert.IsTrue(FItem.CreatedAt = 0, 'TDateTime');
end;

procedure TJsonTypeTests.Read_NullIntoVariant_IsNull;
begin
  FItem.Extra := 5;
  ReadInto('{"extra":null}');
  Assert.IsTrue(VarIsNull(FItem.Extra));
end;

procedure TJsonTypeTests.Read_WrongType_Raises;
begin
  FItem.Id := 5;
  CheckReadRefused('{"id":"abc"}');
  CheckReadRefused('{"id":1.5}');
  CheckReadRefused('{"id":3000000000}');
  CheckReadRefused('{"price":"abc"}');
  CheckReadRefused('{"active":"maybe"}');
  CheckReadRefused('{"createdAt":"yesterday"}');
  Assert.AreEqual(5, FItem.Id, 'the refused value was not written');
end;

procedure TJsonTypeTests.Read_NewInstance_IsFilled;
var
  LJSON: TJSONValue;
  LItem: TJsonItem;
begin
  LJSON := TJSONObject.ParseJSONValue('{"id":8,"name":"Nut"}');
  try
    LItem := TBridgeNeon.JSONToObject<TJsonItem>(LJSON);
    try
      Assert.AreEqual(8, LItem.Id);
      CheckText('Nut', LItem.Name);
    finally
      LItem.Free;
    end;
  finally
    LJSON.Free;
  end;
end;

{ TJsonHiddenTests }

procedure TJsonHiddenTests.TearDown;
begin
  TBridgeResponseProtectionManager.ClearCurrentSubject;
  TBridgeResponseProtectionManager.SetPrivilegeResolver(nil);
end;

procedure TJsonHiddenTests.Allow(const APrivilege: string);
begin
  TBridgeResponseProtectionManager.SetPrivilegeResolver(TFixedResolver.Create(APrivilege));
  TBridgeResponseProtectionManager.SetCurrentSubject(
    TBridgePrivilegeSubject.Create('1', 'user', '', nil));
end;

function TJsonHiddenTests.WriteProtected: TJSONObject;
var
  LItem: TJsonProtected;
begin
  LItem := TJsonProtected.Create;
  try
    LItem.Id := 1;
    LItem.Removed := 'secret-a';
    LItem.Emptied := 'secret-b';
    LItem.Masked := 'secret-c';
    LItem.OnProperty := 'secret-d';
    Result := TBridgeNeon.ObjectToJSONObject(LItem);
  finally
    LItem.Free;
  end;
end;

procedure TJsonHiddenTests.Ignored_AreNotWritten;
var
  LItem: TJsonHidden;
  LJSON: TJSONObject;
begin
  LItem := TJsonHidden.Create;
  LJSON := nil;
  try
    LItem.Id := 1;
    LItem.Both := 'secret';
    LItem.Password := 'secret';
    LItem.Status := 'open';
    LItem.Token := 'secret';
    LItem.Internal := 'secret';
    LJSON := TBridgeNeon.ObjectToJSONObject(LItem);

    CheckText('{"id":1,"status":"open"}', LJSON.ToJSON);
  finally
    LJSON.Free;
    LItem.Free;
  end;
end;

procedure TJsonHiddenTests.Ignored_AreNotRead;
var
  LItem: TJsonHidden;
  LJSON: TJSONValue;
begin
  LItem := TJsonHidden.Create;
  LJSON := TJSONObject.ParseJSONValue(
    '{"id":1,"both":"x","password":"new","status":"x","token":"x","internal":"x"}');
  try
    LItem.Status := 'open';
    TBridgeNeon.JSONToObject(LItem, LJSON);

    Assert.AreEqual(1, LItem.Id);
    CheckText('new', LItem.Password, 'accepted from the client');
    CheckText('open', LItem.Status, 'not accepted from the client');
    CheckText('', LItem.Both, 'field attribute');
    CheckText('', LItem.Token, 'property attribute');
    CheckText('', LItem.Internal, '[Ignore]');
  finally
    LJSON.Free;
    LItem.Free;
  end;
end;

procedure TJsonHiddenTests.IsFieldSerialized_FollowsTheAttributes;
var
  LContext: TRttiContext;
  LType: TRttiType;

  function Serialized(const AField: string): Boolean;
  begin
    Result := TBridgeNeon.IsFieldSerialized(TJsonHidden, LType.GetField(AField));
  end;

begin
  LContext := TRttiContext.Create;
  try
    LType := LContext.GetType(TJsonHidden);
    Assert.IsTrue(Serialized('FId'), 'FId');
    Assert.IsTrue(Serialized('FStatus'), 'FStatus');
    Assert.IsFalse(Serialized('FBoth'), 'FBoth');
    Assert.IsFalse(Serialized('FPassword'), 'FPassword');
    Assert.IsFalse(Serialized('FToken'), 'FToken');
    Assert.IsFalse(Serialized('FInternal'), 'FInternal');
  finally
    LContext.Free;
  end;
end;

procedure TJsonHiddenTests.Protected_WithoutSubject_IsDenied;
var
  LJSON: TJSONObject;
begin
  LJSON := WriteProtected;
  try
    CheckText('{"id":1,"emptied":null,"masked":"###"}', LJSON.ToJSON);
  finally
    LJSON.Free;
  end;
end;

procedure TJsonHiddenTests.Protected_WithOtherPrivilege_IsDenied;
var
  LJSON: TJSONObject;
begin
  Allow('json.view.other');
  LJSON := WriteProtected;
  try
    Assert.IsFalse(LJSON.ToJSON.Contains('secret'), LJSON.ToJSON);
  finally
    LJSON.Free;
  end;
end;

procedure TJsonHiddenTests.Protected_WithPrivilege_IsShown(const APrivilege: string);
var
  LJSON: TJSONObject;
begin
  Allow(APrivilege);
  LJSON := WriteProtected;
  try
    CheckText('{"id":1,"removed":"secret-a","emptied":"secret-b","masked":"secret-c",' +
      '"onProperty":"secret-d"}', LJSON.ToJSON);
  finally
    LJSON.Free;
  end;
end;

procedure TJsonHiddenTests.Protected_InList_IsDeniedInEveryRow;
var
  LList: TObjectList<TJsonProtected>;
  LText: string;
  I: Integer;
begin
  LList := TObjectList<TJsonProtected>.Create(True);
  try
    for I := 1 to 3 do
    begin
      LList.Add(TJsonProtected.Create);
      LList.Last.Removed := 'secret';
      LList.Last.Masked := 'secret';
    end;
    LText := TBridgeNeon.ListToJSONString<TJsonProtected>(LList);
    Assert.IsFalse(LText.Contains('secret'), LText);
    Assert.IsTrue(LText.Contains('###'), LText);
  finally
    LList.Free;
  end;
end;

{ TJsonRelationTests }

procedure TJsonRelationTests.Cycle_StopsAtTheFirstLevel;
var
  LParent: TJsonParent;
  LJSON: TJSONObject;
  LChild: TJSONObject;
begin
  LParent := TJsonParent.Create;
  LJSON := nil;
  try
    LParent.Id := 1;
    LParent.Children.Add(TJsonChild.Create);
    LParent.Children.Last.Id := 2;
    LParent.Children.Last.Parent := LParent;

    LJSON := TBridgeNeon.ObjectToJSONObject(LParent);
    Assert.IsTrue(LJSON.GetValue('children') is TJSONArray, LJSON.ToJSON);
    Assert.AreEqual(1, TJSONArray(LJSON.GetValue('children')).Count);
    LChild := TJSONArray(LJSON.GetValue('children')).Items[0] as TJSONObject;
    CheckText('2', LChild.GetValue('id').ToJSON);
    Assert.IsFalse(Has(LChild, 'parent'), 'the child does not repeat the parent');
  finally
    LJSON.Free;
    LParent.Free;
  end;
end;

procedure TJsonRelationTests.NilRelation_IsLeftOut;
var
  LChild: TJsonChild;
  LJSON: TJSONObject;
begin
  LChild := TJsonChild.Create;
  LJSON := nil;
  try
    LChild.Id := 2;
    LJSON := TBridgeNeon.ObjectToJSONObject(LChild);
    CheckText('2', LJSON.GetValue('id').ToJSON);
    Assert.IsFalse(LJSON.GetValue('parent') is TJSONObject, LJSON.ToJSON);
  finally
    LJSON.Free;
    LChild.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TJsonTypeTests);
  TDUnitX.RegisterTestFixture(TJsonHiddenTests);
  TDUnitX.RegisterTestFixture(TJsonRelationTests);

end.
