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
    [Column('SITUATION')]
    [JsonIgnore(False, True)]
    FSituation: string;
    [Column('TOKEN')]
    FToken: string;
    [Ignore]
    FInternal: string;
  public
    property Id: Integer read FId write FId;
    property Both: string read FBoth write FBoth;
    property Password: string read FPassword write FPassword;
    // Not "Status": the compiler of Delphi 11 takes it for a member of TObject and
    // sometimes refuses the unit with E2004.
    property Situation: string read FSituation write FSituation;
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

  // Subclasses without [Entity] of their own.
  TJsonHiddenChild = class(TJsonHidden)
  private
    [Column('EXTRA')]
    FExtra: string;
    [Column('SECRET')]
    [JsonIgnore]
    FSecret: string;
  public
    property Extra: string read FExtra write FExtra;
    property Secret: string read FSecret write FSecret;
  end;

  // Declares the property again without the attribute.
  TJsonHiddenGrandChild = class(TJsonHiddenChild)
  public
    property Token: string read FToken write FToken;
  end;

  // Declares the property again with another rule.
  TJsonHiddenReopened = class(TJsonHidden)
  public
    [JsonIgnore(False, True)]
    property Token: string read FToken write FToken;
  end;

  TJsonProtectedChild = class(TJsonProtected)
  public
    property OnProperty: string read FOnProperty write FOnProperty;
  end;

  [Entity('JSON_OWNER')]
  TJsonOwner = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [HasMany('ID_OWNER')]
    FItems: TObjectList<TJsonHiddenChild>;
    [BelongsTo('ID_FIRST')]
    FFirst: TJsonHiddenChild;
  public
    constructor Create;
    destructor Destroy; override;
    property Id: Integer read FId write FId;
    property Items: TObjectList<TJsonHiddenChild> read FItems;
    property First: TJsonHiddenChild read FFirst;
  end;

  TJsonOwnerChild = class(TJsonOwner);

  // No [Entity] in the hierarchy.
  TJsonPlain = class
  private
    [JsonIgnore]
    FName: string;
    FLevel: Byte;
  public
    property Name: string read FName write FName;
    property Level: Byte read FLevel write FLevel;
  end;

  TJsonPlainChild = class(TJsonPlain)
  private
    FColor: string;
  public
    property Color: string read FColor write FColor;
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
  [Category('Security')]
  TJsonSubclassTests = class
  private
    procedure Fill(AItem: TJsonHidden);
    procedure CheckOutput(AJSON: TJSONValue);
  public
    [Test]
    procedure Write_HidesTheInheritedFields;
    [Test]
    procedure Write_PropertyDeclaredAgain_StaysHidden;
    [Test]
    procedure Write_NearestAttribute_Wins;
    [Test]
    procedure Write_ProtectedFields_AreDenied;
    [Test]
    procedure Write_List_HidesTheInheritedFields;
    [Test]
    procedure Write_ListObject_HidesTheInheritedFields;
    [Test]
    procedure Write_Relations_HideTheInheritedFields;
    [Test]
    procedure Read_SkipsTheInheritedFields;
    [Test]
    procedure Read_List_SkipsTheInheritedFields;
    [Test]
    procedure IsFieldSerialized_FollowsTheParent;
    [Test]
    procedure PlainClass_IsNotAnEntity;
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

{ TJsonOwner }

constructor TJsonOwner.Create;
begin
  inherited Create;
  FItems := TObjectList<TJsonHiddenChild>.Create(True);
  FFirst := TJsonHiddenChild.Create;
end;

destructor TJsonOwner.Destroy;
begin
  FFirst.Free;
  FItems.Free;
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
    LItem.Situation := 'open';
    LItem.Token := 'secret';
    LItem.Internal := 'secret';
    LJSON := TBridgeNeon.ObjectToJSONObject(LItem);

    CheckText('{"id":1,"situation":"open"}', LJSON.ToJSON);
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
    '{"id":1,"both":"x","password":"new","situation":"x","token":"x","internal":"x"}');
  try
    LItem.Situation := 'open';
    TBridgeNeon.JSONToObject(LItem, LJSON);

    Assert.AreEqual(1, LItem.Id);
    CheckText('new', LItem.Password, 'accepted from the client');
    CheckText('open', LItem.Situation, 'not accepted from the client');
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
    Assert.IsTrue(Serialized('FSituation'), 'FSituation');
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

{ TJsonSubclassTests }

procedure TJsonSubclassTests.Fill(AItem: TJsonHidden);
begin
  AItem.Id := 1;
  AItem.Both := 'secret';
  AItem.Password := 'secret';
  AItem.Situation := 'open';
  AItem.Token := 'secret';
  AItem.Internal := 'secret';
  if AItem is TJsonHiddenChild then
  begin
    TJsonHiddenChild(AItem).Extra := 'more';
    TJsonHiddenChild(AItem).Secret := 'secret';
  end;
end;

procedure TJsonSubclassTests.CheckOutput(AJSON: TJSONValue);
var
  LJSON: TJSONObject;
begin
  Assert.IsTrue(AJSON is TJSONObject, 'object');
  LJSON := TJSONObject(AJSON);
  Assert.IsFalse(LJSON.ToJSON.Contains('secret'), LJSON.ToJSON);
  Assert.AreEqual(3, LJSON.Count, LJSON.ToJSON);
  CheckText('1', LJSON.GetValue('id').ToJSON);
  CheckText('"open"', LJSON.GetValue('situation').ToJSON);
  CheckText('"more"', LJSON.GetValue('extra').ToJSON);
end;

procedure TJsonSubclassTests.Write_HidesTheInheritedFields;
var
  LItem: TJsonHiddenChild;
  LJSON: TJSONObject;
begin
  LItem := TJsonHiddenChild.Create;
  LJSON := nil;
  try
    Fill(LItem);
    LJSON := TBridgeNeon.ObjectToJSONObject(LItem);
    CheckOutput(LJSON);
  finally
    LJSON.Free;
    LItem.Free;
  end;
end;

procedure TJsonSubclassTests.Write_PropertyDeclaredAgain_StaysHidden;
var
  LItem: TJsonHiddenGrandChild;
  LJSON: TJSONObject;
begin
  LItem := TJsonHiddenGrandChild.Create;
  LJSON := nil;
  try
    Fill(LItem);
    LJSON := TBridgeNeon.ObjectToJSONObject(LItem);
    CheckOutput(LJSON);
  finally
    LJSON.Free;
    LItem.Free;
  end;
end;

procedure TJsonSubclassTests.Write_NearestAttribute_Wins;
var
  LItem: TJsonHiddenReopened;
  LJSON: TJSONObject;
  LInput: TJSONValue;
begin
  LItem := TJsonHiddenReopened.Create;
  LJSON := nil;
  LInput := TJSONObject.ParseJSONValue('{"token":"changed"}');
  try
    LItem.Token := 'shown';
    LJSON := TBridgeNeon.ObjectToJSONObject(LItem);
    Assert.IsTrue(Has(LJSON, 'token'), LJSON.ToJSON);
    TBridgeNeon.JSONToObject(LItem, LInput);
    CheckText('shown', LItem.Token, 'not accepted from the client');
  finally
    LInput.Free;
    LJSON.Free;
    LItem.Free;
  end;
end;

procedure TJsonSubclassTests.Write_ProtectedFields_AreDenied;
var
  LItem: TJsonProtectedChild;
  LJSON: TJSONObject;
begin
  LItem := TJsonProtectedChild.Create;
  LJSON := nil;
  try
    LItem.Id := 1;
    LItem.Removed := 'secret';
    LItem.Emptied := 'secret';
    LItem.Masked := 'secret';
    LItem.OnProperty := 'secret';
    LJSON := TBridgeNeon.ObjectToJSONObject(LItem);
    CheckText('{"id":1,"emptied":null,"masked":"###"}', LJSON.ToJSON);
  finally
    LJSON.Free;
    LItem.Free;
  end;
end;

procedure TJsonSubclassTests.Write_List_HidesTheInheritedFields;
var
  LList: TObjectList<TJsonHiddenChild>;
  LArray: TJSONArray;
begin
  LList := TObjectList<TJsonHiddenChild>.Create(True);
  LArray := nil;
  try
    LList.Add(TJsonHiddenChild.Create);
    LList.Add(TJsonHiddenGrandChild.Create);
    Fill(LList[0]);
    Fill(LList[1]);
    LArray := TBridgeNeon.ListToJSONArray<TJsonHiddenChild>(LList);
    Assert.AreEqual(2, LArray.Count);
    CheckOutput(LArray.Items[0]);
    CheckOutput(LArray.Items[1]);
  finally
    LArray.Free;
    LList.Free;
  end;
end;

procedure TJsonSubclassTests.Write_ListObject_HidesTheInheritedFields;
var
  LList: TObjectList<TJsonHiddenChild>;
  LJSON: TJSONValue;
begin
  // The list itself goes through Neon, which picks the serializer of the items.
  LList := TObjectList<TJsonHiddenChild>.Create(True);
  LJSON := nil;
  try
    LList.Add(TJsonHiddenChild.Create);
    Fill(LList[0]);
    LJSON := TBridgeNeon.ObjectToJSON(LList);
    Assert.IsTrue(LJSON is TJSONArray, LJSON.ToJSON);
    CheckOutput(TJSONArray(LJSON).Items[0]);
  finally
    LJSON.Free;
    LList.Free;
  end;
end;

procedure TJsonSubclassTests.Write_Relations_HideTheInheritedFields;
var
  LOwner: TJsonOwner;
  LJSON: TJSONObject;
  LClass: TClass;
begin
  for LClass in TArray<TClass>.Create(TJsonOwner, TJsonOwnerChild) do
  begin
    if LClass = TJsonOwner then
      LOwner := TJsonOwner.Create
    else
      LOwner := TJsonOwnerChild.Create;
    LJSON := nil;
    try
      LOwner.Id := 9;
      Fill(LOwner.First);
      LOwner.Items.Add(TJsonHiddenChild.Create);
      Fill(LOwner.Items[0]);
      LJSON := TBridgeNeon.ObjectToJSONObject(LOwner);
      CheckOutput(LJSON.GetValue('first'));
      Assert.IsTrue(LJSON.GetValue('items') is TJSONArray, LJSON.ToJSON);
      CheckOutput(TJSONArray(LJSON.GetValue('items')).Items[0]);
    finally
      LJSON.Free;
      LOwner.Free;
    end;
  end;
end;

procedure TJsonSubclassTests.Read_SkipsTheInheritedFields;
var
  LItem: TJsonHiddenGrandChild;
  LJSON: TJSONValue;
begin
  LItem := TJsonHiddenGrandChild.Create;
  LJSON := TJSONObject.ParseJSONValue('{"id":1,"both":"x","password":"new","situation":"x",' +
    '"token":"x","internal":"x","extra":"more","secret":"x"}');
  try
    LItem.Situation := 'open';
    TBridgeNeon.JSONToObject(LItem, LJSON);
    Assert.AreEqual(1, LItem.Id);
    CheckText('new', LItem.Password, 'accepted from the client');
    CheckText('more', LItem.Extra);
    CheckText('open', LItem.Situation, 'situation');
    CheckText('', LItem.Both, 'both');
    CheckText('', LItem.Token, 'token');
    CheckText('', LItem.Internal, 'internal');
    CheckText('', LItem.Secret, 'secret');
  finally
    LJSON.Free;
    LItem.Free;
  end;
end;

procedure TJsonSubclassTests.Read_List_SkipsTheInheritedFields;
var
  LList: TObjectList<TJsonHiddenChild>;
  LJSON: TJSONValue;
begin
  LList := TObjectList<TJsonHiddenChild>.Create(True);
  LJSON := TJSONObject.ParseJSONValue('[{"id":1,"extra":"more","both":"x","situation":"x","token":"x"}]');
  try
    TBridgeNeon.JSONToObject(LList, LJSON);
    Assert.AreEqual(1, Integer(LList.Count));
    Assert.AreEqual(1, LList[0].Id);
    CheckText('more', LList[0].Extra);
    CheckText('', LList[0].Both, 'both');
    CheckText('', LList[0].Situation, 'situation');
    CheckText('', LList[0].Token, 'token');
  finally
    LJSON.Free;
    LList.Free;
  end;
end;

procedure TJsonSubclassTests.IsFieldSerialized_FollowsTheParent;
var
  LContext: TRttiContext;
  LType: TRttiType;
begin
  LContext := TRttiContext.Create;
  try
    LType := LContext.GetType(TJsonHiddenGrandChild);
    Assert.IsTrue(TBridgeNeon.IsFieldSerialized(TJsonHiddenGrandChild, LType.GetField('FExtra')), 'FExtra');
    Assert.IsFalse(TBridgeNeon.IsFieldSerialized(TJsonHiddenGrandChild, LType.GetField('FBoth')), 'FBoth');
    Assert.IsFalse(TBridgeNeon.IsFieldSerialized(TJsonHiddenGrandChild, LType.GetField('FToken')), 'FToken');
  finally
    LContext.Free;
  end;
end;

procedure TJsonSubclassTests.PlainClass_IsNotAnEntity;
var
  LItem: TJsonPlainChild;
  LJSON: TJSONObject;
begin
  // Every field is written, as before: Byte is not a column type and the
  // attributes of the framework only count in entities.
  LItem := TJsonPlainChild.Create;
  LJSON := nil;
  try
    LItem.Name := 'a';
    LItem.Level := 3;
    LItem.Color := 'red';
    LJSON := TBridgeNeon.ObjectToJSONObject(LItem);
    Assert.AreEqual(3, LJSON.Count, LJSON.ToJSON);
    CheckText('"a"', LJSON.GetValue('name').ToJSON);
    CheckText('3', LJSON.GetValue('level').ToJSON);
    CheckText('"red"', LJSON.GetValue('color').ToJSON);
  finally
    LJSON.Free;
    LItem.Free;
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
  TDUnitX.RegisterTestFixture(TJsonSubclassTests);
  TDUnitX.RegisterTestFixture(TJsonRelationTests);

end.
