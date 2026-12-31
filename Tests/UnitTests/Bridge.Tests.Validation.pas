unit Bridge.Tests.Validation;

// Required fields, text lengths and ranges checked before the entity is saved.

interface

uses
  System.Variants,
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes,
  Bridge.MetaData.Validation.Helper;

type
  [Entity('VALID_ITEM')]
  TValidItem = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME', 5, False)]
    FName: string;
    [Column('QTY', 0, False)]
    FQuantity: Integer;
    [Column('EXTRA', 0, False)]
    FExtra: Variant;
    [Column('NOTE', 4)]
    FNote: string;
  public
    constructor Create;
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property Quantity: Integer read FQuantity write FQuantity;
    property Extra: Variant read FExtra write FExtra;
    property Note: string read FNote write FNote;
  end;

  [TestFixture]
  TValidationTests = class
  private
    FItem: TValidItem;
    procedure CheckError(const AResult: TValidationResult; const AProperty, ACode: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Required_Filled_IsValid;
    [Test]
    procedure Required_BlankText_IsRefused;
    [Test]
    procedure Required_NullVariant_IsRefused;
    [Test]
    procedure Required_ZeroNumber_IsAValue;
    [Test]
    procedure Required_ReportsEveryField;

    [Test]
    procedure Length_AtTheLimit_IsValid;
    [Test]
    procedure Length_AboveTheLimit_IsRefused;
    [Test]
    procedure Length_AccentsCountAsOneCharacter;

    [Test]
    procedure Object_JoinsBothChecks;
    [Test]
    procedure Object_Nil_IsRefused;
    [Test]
    procedure Property_ChecksOnlyTheGivenOne;
    [Test]
    procedure Property_Unknown_IsRefused;

    [Test]
    procedure Range_Limits_AreIncluded;
    [Test]
    procedure Range_Int64_IsComparedWhole;
    [Test]
    procedure Range_Float_IsCompared;
    [Test]
    procedure Range_Null_IsNotChecked;

    [Test]
    procedure Result_FindsErrorsByProperty;
  end;

implementation

uses
  System.SysUtils,
  System.TypInfo,
  Bridge.MetaData.Consts;

{ TValidItem }

constructor TValidItem.Create;
begin
  inherited Create;
  FName := 'abc';
  FExtra := 1;
end;

{ TValidationTests }

procedure TValidationTests.Setup;
begin
  FItem := TValidItem.Create;
end;

procedure TValidationTests.TearDown;
begin
  FItem.Free;
end;

procedure TValidationTests.CheckError(const AResult: TValidationResult; const AProperty, ACode: string);
begin
  Assert.IsFalse(AResult.IsValid);
  Assert.AreEqual(1, Integer(Length(AResult.Errors)), AResult.ToString);
  Assert.AreEqual(AProperty, AResult.Errors[0].PropertyName);
  Assert.AreEqual(ACode, AResult.Errors[0].ErrorCode);
end;

procedure TValidationTests.Required_Filled_IsValid;
var
  LResult: TValidationResult;
begin
  LResult := TValidationHelper.ValidateRequiredFields(FItem);
  Assert.IsTrue(LResult.IsValid, LResult.ToString);
  Assert.AreEqual(0, Integer(Length(LResult.Errors)));
end;

procedure TValidationTests.Required_BlankText_IsRefused;
begin
  FItem.Name := '';
  CheckError(TValidationHelper.ValidateRequiredFields(FItem), 'Name', TMetaDataConsts.ERR_REQUIRED);
  FItem.Name := '   ';
  CheckError(TValidationHelper.ValidateRequiredFields(FItem), 'Name', TMetaDataConsts.ERR_REQUIRED);
end;

procedure TValidationTests.Required_NullVariant_IsRefused;
begin
  FItem.Extra := Null;
  CheckError(TValidationHelper.ValidateRequiredFields(FItem), 'Extra', TMetaDataConsts.ERR_REQUIRED);
  FItem.Extra := Unassigned;
  CheckError(TValidationHelper.ValidateRequiredFields(FItem), 'Extra', TMetaDataConsts.ERR_REQUIRED);
end;

procedure TValidationTests.Required_ZeroNumber_IsAValue;
begin
  FItem.Quantity := 0;
  Assert.IsTrue(TValidationHelper.ValidateRequiredFields(FItem).IsValid);
end;

procedure TValidationTests.Required_ReportsEveryField;
var
  LResult: TValidationResult;
begin
  FItem.Name := '';
  FItem.Extra := Null;
  LResult := TValidationHelper.ValidateRequiredFields(FItem);
  Assert.AreEqual(2, Integer(Length(LResult.Errors)));
  Assert.AreEqual('The field Name is required.' + sLineBreak + 'The field Extra is required.',
    LResult.ToString);
end;

procedure TValidationTests.Length_AtTheLimit_IsValid;
begin
  FItem.Name := '12345';
  FItem.Note := '1234';
  Assert.IsTrue(TValidationHelper.ValidateFieldLengths(FItem).IsValid);
end;

procedure TValidationTests.Length_AboveTheLimit_IsRefused;
var
  LResult: TValidationResult;
begin
  FItem.Name := '123456';
  LResult := TValidationHelper.ValidateFieldLengths(FItem);
  CheckError(LResult, 'Name', TMetaDataConsts.ERR_MAX_LENGTH);
  Assert.AreEqual('The field Name exceeds the maximum length of 5 characters (current: 6).',
    LResult.ToString);
end;

procedure TValidationTests.Length_AccentsCountAsOneCharacter;
begin
  // Five letters with an accent, ten bytes in UTF-8.
  FItem.Name := StringOfChar(Char(#$00E7), 5);
  Assert.IsTrue(TValidationHelper.ValidateFieldLengths(FItem).IsValid);
end;

procedure TValidationTests.Object_JoinsBothChecks;
var
  LResult: TValidationResult;
begin
  FItem.Name := '';
  FItem.Note := '12345';
  LResult := TValidationHelper.ValidateObject(FItem);
  Assert.IsFalse(LResult.IsValid);
  Assert.AreEqual(2, Integer(Length(LResult.Errors)));
  Assert.AreEqual(TMetaDataConsts.ERR_REQUIRED, LResult.GetErrorByProperty('Name').ErrorCode);
  Assert.AreEqual(TMetaDataConsts.ERR_MAX_LENGTH, LResult.GetErrorByProperty('Note').ErrorCode);
end;

procedure TValidationTests.Object_Nil_IsRefused;
begin
  CheckError(TValidationHelper.ValidateObject(nil), 'Object', TMetaDataConsts.ERR_NULL_OBJ);
  CheckError(TValidationHelper.ValidateRequiredFields(nil), 'Object', TMetaDataConsts.ERR_NULL_OBJ);
  CheckError(TValidationHelper.ValidateFieldLengths(nil), 'Object', TMetaDataConsts.ERR_NULL_OBJ);
  CheckError(TValidationHelper.ValidateProperty(nil, 'Name'), 'Object', TMetaDataConsts.ERR_NULL_OBJ);
end;

procedure TValidationTests.Property_ChecksOnlyTheGivenOne;
begin
  FItem.Name := '';
  FItem.Note := '12345';
  CheckError(TValidationHelper.ValidateProperty(FItem, 'name'), 'Name', TMetaDataConsts.ERR_REQUIRED);
  Assert.IsTrue(TValidationHelper.ValidateProperty(FItem, 'Quantity').IsValid);
end;

procedure TValidationTests.Property_Unknown_IsRefused;
begin
  CheckError(TValidationHelper.ValidateProperty(FItem, 'Color'), 'Color', TMetaDataConsts.ERR_PROP_NOT_FOUND);
end;

procedure TValidationTests.Range_Limits_AreIncluded;
begin
  Assert.AreEqual('', TValidationHelper.ValidateRange(1, 1, 5, tkInteger, 'Quantity').ErrorCode);
  Assert.AreEqual('', TValidationHelper.ValidateRange(5, 1, 5, tkInteger, 'Quantity').ErrorCode);
  Assert.AreEqual(TMetaDataConsts.ERR_RANGE,
    TValidationHelper.ValidateRange(0, 1, 5, tkInteger, 'Quantity').ErrorCode);
  Assert.AreEqual(TMetaDataConsts.ERR_RANGE,
    TValidationHelper.ValidateRange(6, 1, 5, tkInteger, 'Quantity').ErrorCode);
end;

procedure TValidationTests.Range_Int64_IsComparedWhole;
var
  LValue, LMax: Int64;
begin
  LValue := 5000000000;
  LMax := 6000000000;
  Assert.AreEqual('', TValidationHelper.ValidateRange(LValue, 1, LMax, tkInt64, 'Id').ErrorCode);
  Assert.AreEqual(TMetaDataConsts.ERR_RANGE,
    TValidationHelper.ValidateRange(LValue, 1, 10, tkInt64, 'Id').ErrorCode);
end;

procedure TValidationTests.Range_Float_IsCompared;
begin
  Assert.AreEqual('', TValidationHelper.ValidateRange(1.5, 1, 2, tkFloat, 'Price').ErrorCode);
  Assert.AreEqual(TMetaDataConsts.ERR_RANGE,
    TValidationHelper.ValidateRange(2.5, 1, 2, tkFloat, 'Price').ErrorCode);
end;

procedure TValidationTests.Range_Null_IsNotChecked;
begin
  Assert.AreEqual('', TValidationHelper.ValidateRange(Null, 1, 2, tkInteger, 'Quantity').ErrorCode);
end;

procedure TValidationTests.Result_FindsErrorsByProperty;
var
  LResult: TValidationResult;
begin
  FItem.Name := '';
  LResult := TValidationHelper.ValidateRequiredFields(FItem);
  Assert.IsTrue(LResult.HasError('name'));
  Assert.IsFalse(LResult.HasError('Note'));
  Assert.AreEqual('', LResult.GetErrorByProperty('Note').ErrorCode);
end;

initialization
  TDUnitX.RegisterTestFixture(TValidationTests);

end.
