unit Bridge.Tests.MetaData;

// Entity metadata: attributes on fields and properties, keys, name lookup,
// cache, soft delete and the EBridgeMetaDataError cases. No database.

interface

uses
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes;

type
  // Mapped by attributes on the fields, except NOTE_TEXT and Temp.
  [Entity('META_ITEM')]
  [Audit]
  TMetaItem = class
  private
    [Id(False)]
    [Column('ITEM_ID', 0, False)]
    FId: Int64;
    [CompositeKey]
    [Column('COMPANY_ID', 0, False)]
    FIdCompany: Integer;
    [Column('ITEM_NAME', 30, False)]
    FName: string;
    [Column('QTY')]
    FQuantity: Integer;
    // Its column has the name of the property above.
    [Column('QUANTITY')]
    FAmount: Integer;
    FPlain: Integer;
    FNote: string;
    [Ignore]
    FHidden: string;
    FTemp: string;
  public
    property Id: Int64 read FId write FId;
    property IdCompany: Integer read FIdCompany write FIdCompany;
    property Name: string read FName write FName;
    property Quantity: Integer read FQuantity write FQuantity;
    property Amount: Integer read FAmount write FAmount;
    property Plain: Integer read FPlain write FPlain;
    [Column('NOTE_TEXT', 10)]
    property Note: string read FNote write FNote;
    property Hidden: string read FHidden write FHidden;
    [Ignore]
    property Temp: string read FTemp write FTemp;
  end;

  // Keys declared on the properties; no [Entity].
  TMetaPropertyKeys = class
  private
    FId: Integer;
    FCompany: Integer;
  public
    [Id(True)]
    [Column('KEY_ID')]
    property Id: Integer read FId write FId;
    [CompositeKey]
    property Company: Integer read FCompany write FCompany;
  end;

  [Entity('META_NO_KEY')]
  TMetaNoKey = class
  private
    [Column('NAME')]
    FName: string;
  public
    property Name: string read FName write FName;
  end;

  [Entity('META_BAD_TYPE')]
  TMetaBadType = class
  private
    [Column('RATE')]
    FRate: Single;
  public
    property Rate: Single read FRate write FRate;
  end;

  [Entity('META_SOFT')]
  TMetaSoft = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('DELETED')]
    [SoftDelete(1, 5)]
    FDeleted: Integer;
  public
    property Id: Integer read FId write FId;
    property Deleted: Integer read FDeleted write FDeleted;
  end;

  // No restore value: the attribute keeps Null.
  [Entity('META_SOFT_DEFAULT')]
  TMetaSoftDefault = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('DELETED')]
    [SoftDelete(1)]
    FDeleted: Integer;
  public
    property Id: Integer read FId write FId;
    property Deleted: Integer read FDeleted write FDeleted;
  end;

  // Same class name as the one in Bridge.Tests.SqlGenerator.
  [Entity('SAME_NAME_META')]
  TSameNameItem = class
  private
    [Id(True)]
    [Column('META_ID')]
    FId: Integer;
  public
    property Id: Integer read FId write FId;
  end;

  [TestFixture]
  TMetaDataManagerTests = class
  public
    [Test]
    procedure TableName_ComesFromEntityOrClass;
    [Test]
    procedure Keys_OnFields_AreFound;
    [Test]
    procedure Keys_OnProperties_AreFound;
    [Test]
    procedure Keys_Missing_AreEmpty;
    [Test]
    procedure IgnoredMembers_AreNotMapped;
    [Test]
    procedure Column_OnProperty_IsUsed;
    [Test]
    procedure Column_Missing_UsesPropertyName;
    [Test]
    procedure RequiredAndLengthLists_FollowTheAttributes;
    [Test]
    procedure Audit_IsFlaggedOnlyWithTheAttribute;

    [Test]
    [TestCase('Property', 'Name,ITEM_NAME')]
    [TestCase('PropertyOtherCase', 'nAmE,ITEM_NAME')]
    [TestCase('Column', 'item_name,ITEM_NAME')]
    [TestCase('PropertyWinsOverColumn', 'quantity,QTY')]
    procedure TryFindProperty_KnownName_IsFound(const AName, AColumn: string);

    [Test]
    [TestCase('Unknown', 'Color')]
    [TestCase('Ignored', 'Hidden')]
    [TestCase('FieldName', 'FName')]
    [TestCase('Sql', 'ITEM_NAME OR 1=1')]
    [TestCase('Spaces', ' Name ')]
    procedure TryFindProperty_UnknownName_IsRefused(const AName: string);
    [Test]
    procedure TryFindProperty_EmptyName_IsRefused;

    [Test]
    procedure ResolveColumnName_PropertyAndTags;
    [Test]
    procedure ResolveColumnName_TagWithoutKey_Raises;
    [Test]
    procedure ColumnHelpers_ReturnTheColumn;
    [Test]
    procedure IsAutoIncrement_NilObject_Raises;

    [Test]
    procedure Cache_KeepsOneEntryPerClass;
    [Test]
    procedure Cache_DoesNotKeepARefusedClass;
    [Test]
    procedure Cache_ClassesWithTheSameName_AreNotMixed;

    [Test]
    procedure SoftDelete_WritesBothValues;
    [Test]
    procedure SoftDelete_WithoutAttribute_DoesNothing;
    [Test]
    procedure SoftDelete_WithoutRestoreValue_ClearsTheField;
  end;

implementation

uses
  System.SysUtils,
  System.TypInfo,
  Bridge.MetaData.Consts,
  Bridge.MetaData.Manager,
  Bridge.Tests.SqlGenerator;

function MetaOf(AClass: TClass): TEntityMetaData;
begin
  Result := TMetaDataManager.Instance.GetMetaData(AClass);
end;

function Columns(const AProperties: TArray<TPropertyMeta>): string;
var
  LMeta: TPropertyMeta;
begin
  Result := '';
  for LMeta in AProperties do
    Result := Result + LMeta.ColumnName + ';';
end;

// Assert.AreEqual ignores the case of strings by default.
procedure CheckText(const AExpected, AActual: string; const AMessage: string = '');
begin
  Assert.AreEqual(AExpected, AActual, False, AMessage);
end;

{ TMetaDataManagerTests }

procedure TMetaDataManagerTests.TableName_ComesFromEntityOrClass;
begin
  CheckText('META_ITEM', TMetaDataManager.Instance.GetTableName(TMetaItem));
  CheckText('TMetaPropertyKeys', TMetaDataManager.Instance.GetTableName(TMetaPropertyKeys));
end;

procedure TMetaDataManagerTests.Keys_OnFields_AreFound;
var
  LMeta: TEntityMetaData;
begin
  LMeta := MetaOf(TMetaItem);
  CheckText('FId', LMeta.PrimaryKeyField.Name);
  CheckText('ITEM_ID', LMeta.PrimaryKeyColumn);
  Assert.IsTrue(LMeta.PrimaryKeyTypeKind = tkInt64, 'key type');
  Assert.IsFalse(LMeta.IsAutoIncrement, '[Id(False)]');
  CheckText('FIdCompany', LMeta.CompositeKeyField.Name);
  CheckText('COMPANY_ID', LMeta.CompositeKeyColumn);
end;

procedure TMetaDataManagerTests.Keys_OnProperties_AreFound;
var
  LMeta: TEntityMetaData;
begin
  LMeta := MetaOf(TMetaPropertyKeys);
  CheckText('FId', LMeta.PrimaryKeyField.Name);
  CheckText('KEY_ID', LMeta.PrimaryKeyColumn);
  Assert.IsTrue(LMeta.IsAutoIncrement, '[Id(True)]');
  CheckText('Company', LMeta.CompositeKeyColumn);
  CheckText('Company;', Columns(LMeta.RequiredProperties));
end;

procedure TMetaDataManagerTests.Keys_Missing_AreEmpty;
var
  LMeta: TEntityMetaData;
begin
  LMeta := MetaOf(TMetaNoKey);
  Assert.IsFalse(Assigned(LMeta.PrimaryKeyField), 'primary key');
  Assert.IsFalse(Assigned(LMeta.CompositeKeyField), 'composite key');
  Assert.AreEqual(-1, LMeta.PrimaryKeyOffset);
  Assert.AreEqual(-1, LMeta.CompositeKeyOffset);
  CheckText('', LMeta.PrimaryKeyColumn);
  Assert.IsFalse(LMeta.IsAutoIncrement);
end;

procedure TMetaDataManagerTests.IgnoredMembers_AreNotMapped;
begin
  // Hidden has [Ignore] on the field and Temp on the property.
  CheckText('ITEM_ID;COMPANY_ID;ITEM_NAME;QTY;QUANTITY;Plain;NOTE_TEXT;',
    Columns(MetaOf(TMetaItem).AllProperties));
end;

procedure TMetaDataManagerTests.Column_OnProperty_IsUsed;
var
  LMeta: TPropertyMeta;
begin
  Assert.IsTrue(TMetaDataManager.Instance.TryFindProperty(TMetaItem, 'Note', LMeta));
  CheckText('NOTE_TEXT', LMeta.ColumnName);
  Assert.AreEqual(10, LMeta.MaxLength);
  Assert.IsFalse(LMeta.IsRequired);
end;

procedure TMetaDataManagerTests.Column_Missing_UsesPropertyName;
var
  LMeta: TPropertyMeta;
begin
  Assert.IsTrue(TMetaDataManager.Instance.TryFindProperty(TMetaItem, 'Plain', LMeta));
  CheckText('Plain', LMeta.ColumnName);
  Assert.AreEqual(0, LMeta.MaxLength);
  Assert.IsFalse(LMeta.IsRequired);
end;

procedure TMetaDataManagerTests.RequiredAndLengthLists_FollowTheAttributes;
var
  LMeta: TEntityMetaData;
begin
  LMeta := MetaOf(TMetaItem);
  CheckText('ITEM_ID;COMPANY_ID;ITEM_NAME;', Columns(LMeta.RequiredProperties));
  CheckText('ITEM_NAME;NOTE_TEXT;', Columns(LMeta.LengthProperties));
end;

procedure TMetaDataManagerTests.Audit_IsFlaggedOnlyWithTheAttribute;
begin
  Assert.IsTrue(MetaOf(TMetaItem).AuditEnabled);
  Assert.IsFalse(MetaOf(TMetaNoKey).AuditEnabled);
end;

procedure TMetaDataManagerTests.TryFindProperty_KnownName_IsFound(const AName, AColumn: string);
var
  LMeta: TPropertyMeta;
begin
  Assert.IsTrue(TMetaDataManager.Instance.TryFindProperty(TMetaItem, AName, LMeta));
  CheckText(AColumn, LMeta.ColumnName);
end;

procedure TMetaDataManagerTests.TryFindProperty_UnknownName_IsRefused(const AName: string);
var
  LMeta: TPropertyMeta;
begin
  Assert.IsFalse(TMetaDataManager.Instance.TryFindProperty(TMetaItem, AName, LMeta));
  Assert.IsFalse(Assigned(LMeta.RttiField), 'no property is returned');
end;

procedure TMetaDataManagerTests.TryFindProperty_EmptyName_IsRefused;
begin
  TryFindProperty_UnknownName_IsRefused('');
end;

procedure TMetaDataManagerTests.ResolveColumnName_PropertyAndTags;
var
  LManager: TMetaDataManager;
begin
  LManager := TMetaDataManager.Instance;
  CheckText('ITEM_NAME', LManager.ResolveColumnName(TMetaItem, 'Name'));
  CheckText('ITEM_ID', LManager.ResolveColumnName(TMetaItem, '{ID}'));
  CheckText('ITEM_ID', LManager.ResolveColumnName(TMetaItem, '{id}'));
  CheckText('COMPANY_ID', LManager.ResolveColumnName(TMetaItem, '{EMPRESA}'));
  // Documented: an unknown name comes back unchanged.
  CheckText('Color', LManager.ResolveColumnName(TMetaItem, 'Color'));
end;

procedure TMetaDataManagerTests.ResolveColumnName_TagWithoutKey_Raises;
begin
  Assert.WillRaise(
    procedure
    begin
      TMetaDataManager.Instance.ResolveColumnName(TMetaNoKey, '{ID}');
    end,
    EBridgeMetaDataError, '{ID}');
  Assert.WillRaise(
    procedure
    begin
      TMetaDataManager.Instance.ResolveColumnName(TMetaNoKey, '{EMPRESA}');
    end,
    EBridgeMetaDataError, '{EMPRESA}');
end;

procedure TMetaDataManagerTests.ColumnHelpers_ReturnTheColumn;
var
  LItem: TMetaItem;
begin
  CheckText('ITEM_NAME', TMetaDataUtils.ColumnOf<TMetaItem>('Name'));
  CheckText('ITEM_ID', TMetaDataUtils.ColumnOf(TMetaItem, '{ID}'));

  LItem := TMetaItem.Create;
  try
    CheckText('QTY', LItem.Column('Quantity'));
    CheckText('QTY', TMetaDataManager.Instance.GetColumnName(LItem, 'Quantity'));
  finally
    LItem.Free;
  end;
end;

procedure TMetaDataManagerTests.IsAutoIncrement_NilObject_Raises;
begin
  Assert.WillRaise(
    procedure
    begin
      TMetaDataManager.Instance.IsAutoIncrement(nil);
    end,
    EBridgeMetaDataError);
end;

procedure TMetaDataManagerTests.Cache_KeepsOneEntryPerClass;
var
  LManager: TMetaDataManager;
begin
  LManager := TMetaDataManager.Instance;
  LManager.ClearCache;
  CheckText(Format(TMetaDataConsts.CACHE_INFO, [0]), LManager.GetCacheInfo);

  LManager.GetMetaData(TMetaItem);
  LManager.GetMetaData(TMetaItem);
  CheckText(Format(TMetaDataConsts.CACHE_INFO, [1]), LManager.GetCacheInfo);

  // The metadata is built again after ClearCache.
  LManager.ClearCache;
  CheckText('ITEM_NAME', LManager.ResolveColumnName(TMetaItem, 'Name'));
end;

procedure TMetaDataManagerTests.Cache_DoesNotKeepARefusedClass;
var
  LManager: TMetaDataManager;
  I: Integer;
begin
  LManager := TMetaDataManager.Instance;
  LManager.ClearCache;
  // The second call must raise too, instead of finding partial metadata.
  for I := 1 to 2 do
    Assert.WillRaise(
      procedure
      begin
        LManager.GetMetaData(TMetaBadType);
      end,
      EBridgeMetaDataError);
  CheckText(Format(TMetaDataConsts.CACHE_INFO, [0]), LManager.GetCacheInfo);
end;

procedure TMetaDataManagerTests.Cache_ClassesWithTheSameName_AreNotMixed;
begin
  // With mixed metadata the ORM would use the field offsets of the other class.
  CheckText('SAME_NAME_META', MetaOf(Bridge.Tests.MetaData.TSameNameItem).TableName);
  CheckText('SAME_NAME_SQL', MetaOf(Bridge.Tests.SqlGenerator.TSameNameItem).TableName);
  CheckText('META_ID', MetaOf(Bridge.Tests.MetaData.TSameNameItem).PrimaryKeyColumn);
end;

procedure TMetaDataManagerTests.SoftDelete_WritesBothValues;
var
  LItem: TMetaSoft;
begin
  LItem := TMetaSoft.Create;
  try
    Assert.IsTrue(LItem.ApplySoftDelete);
    Assert.AreEqual(1, LItem.Deleted);
    Assert.IsTrue(LItem.ApplyRestore);
    Assert.AreEqual(5, LItem.Deleted);
  finally
    LItem.Free;
  end;
end;

procedure TMetaDataManagerTests.SoftDelete_WithoutAttribute_DoesNothing;
var
  LItem: TMetaItem;
begin
  LItem := TMetaItem.Create;
  try
    Assert.IsFalse(LItem.ApplySoftDelete);
    Assert.IsFalse(LItem.ApplyRestore);
  finally
    LItem.Free;
  end;
end;

procedure TMetaDataManagerTests.SoftDelete_WithoutRestoreValue_ClearsTheField;
var
  LItem: TMetaSoftDefault;
begin
  LItem := TMetaSoftDefault.Create;
  try
    Assert.IsTrue(LItem.ApplySoftDelete);
    Assert.AreEqual(1, LItem.Deleted);
    Assert.IsTrue(LItem.ApplyRestore);
    Assert.AreEqual(0, LItem.Deleted);
  finally
    LItem.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TMetaDataManagerTests);

end.
