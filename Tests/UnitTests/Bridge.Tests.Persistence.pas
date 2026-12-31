unit Bridge.Tests.Persistence;

// CRUD, column types, reads and soft delete, executed on SQLite in memory.

interface

uses
  System.SysUtils,
  System.Variants,
  System.Generics.Collections,
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes,
  Bridge.Connection.Interfaces,
  Bridge.Base.Model,
  Bridge.Base.Controller,
  Tests.Shared;

type
  [Entity('DB_TYPES')]
  TDbTypes = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('QTY')]
    FQty: Integer;
    [Column('BIG')]
    FBig: Int64;
    [Column('AMOUNT')]
    FAmount: Double;
    [Column('PRICE')]
    FPrice: Currency;
    [Column('ACTIVE')]
    FActive: Boolean;
    [Column('NAME')]
    FName: string;
    [Column('CREATED_AT')]
    FCreatedAt: TDateTime;
    [Column('REF')]
    FRef: Variant;
    [Column('ID_PARENT')]
    [NullIfZero]
    FIdParent: Integer;
    [Column('ID_BIG_PARENT')]
    [NullIfZero]
    FIdBigParent: Int64;
  public
    property Id: Integer read FId write FId;
    property Qty: Integer read FQty write FQty;
    property Big: Int64 read FBig write FBig;
    property Amount: Double read FAmount write FAmount;
    property Price: Currency read FPrice write FPrice;
    property Active: Boolean read FActive write FActive;
    property Name: string read FName write FName;
    property CreatedAt: TDateTime read FCreatedAt write FCreatedAt;
    property Ref: Variant read FRef write FRef;
    property IdParent: Integer read FIdParent write FIdParent;
    property IdBigParent: Int64 read FIdBigParent write FIdBigParent;
  end;

  [Entity('DB_DATES')]
  TDbDates = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('DAY')]
    FDay: TDate;
    [Column('HOUR')]
    FHour: TTime;
  public
    property Id: Integer read FId write FId;
    property Day: TDate read FDay write FDay;
    property Hour: TTime read FHour write FHour;
  end;

  // Key given by the application.
  [Entity('DB_CODE')]
  TDbCode = class
  private
    [Id(False)]
    [Column('CODE')]
    FCode: string;
    [Column('NAME', 10, False)]
    FName: string;
  public
    property Code: string read FCode write FCode;
    property Name: string read FName write FName;
  end;

  [Entity('PERSON')]
  TOwnKeyPerson = class
  private
    [Id(False)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
  public
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
  end;

  [Entity('PERSON')]
  TCountedPerson = class(TPerson)
  public
    class var Alive: Integer;
    constructor Create;
    destructor Destroy; override;
  end;

  TDbModel = class(TBaseModel)
  public
    function HasValue(const ATable, AField, AValue: string): Boolean;
    function HasValueInRow(AId: Integer; const ATable, AField, AValue: string): Boolean;
  end;

  // Binds the entity class, as an application controller does.
  TDbController = class(TBaseController)
  public
    FailBeforeInsert: Boolean;
    constructor CreateFor(AConnection: IConnection; AClass: TClass);
    procedure BeforeInsert(Sender: TObject); override;
  end;

  TDbGenericController = class(TController<TBaseModel>);

  [TestFixture]
  [Category('Database')]
  TDatabaseCrudTests = class
  private
    FConnection: IConnection;
    FController: TDbController;
    function InsertPerson(const AName: string; AAge: Integer): Integer;
    function People: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Insert_FillsTheKeyAndSavesTheRow;
    [Test]
    procedure Insert_OwnKey_IsRequired;
    [Test]
    procedure Insert_RefusedByValidation_SavesNothing;
    [Test]
    procedure Insert_RefusedByTheDatabase_ReportsAndKeepsWorking;
    [Test]
    procedure Insert_HookFailure_SavesNothing;
    [Test]
    procedure Load_MissingRow_LeavesTheEntityAlone;
    [Test]
    procedure Load_ByEveryKeyType;
    [Test]
    procedure Find_ReturnsTheRow;
    [Test]
    procedure Update_ChangesOnlyThatRow;
    [Test]
    procedure Update_MissingRow_ChangesNothing;
    [Test]
    procedure Patch_WritesOnlyTheGivenFields;
    [Test]
    procedure Patch_InvalidFields_ChangeNothing;
    [Test]
    procedure Delete_RemovesOnlyThatRow;
    [Test]
    procedure Save_InsertsOrUpdatesByTheKey;
    [Test]
    procedure SqlInText_IsStoredAsText;
    [Test]
    procedure InjectedConnection_DoesNotOpenTheDefaultDatabase;
  end;

  [TestFixture]
  [Category('Database')]
  TDatabaseTypeTests = class
  private
    FConnection: IConnection;
    FController: TBaseController;
    procedure Fill(AItem: TDbTypes);
    procedure CheckSaved(AId: Integer; const AMessage: string);
    procedure CheckDates(AId: Integer; const AMessage: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure InsertAndUpdate_KeepEveryType;
    [Test]
    procedure Batches_KeepEveryType;
    [Test]
    procedure Nulls_AreNullInTheDatabase;
    [Test]
    procedure Nulls_CanReplaceAValue;
    [Test]
    procedure DateTime_IsStoredAsDate;
    [Test]
    [TestCase('Ascending', 'False,1;2;3;')]
    [TestCase('Descending', 'True,3;2;1;')]
    procedure DateTime_InTheCursor_ReadsEveryPage(ADescending: Boolean; const AExpected: string);
    [Test]
    procedure DateAndTime_KeepTheValue;
    [Test]
    procedure DateAndTime_InBatches_KeepTheValue;
    [Test]
    [DUnitX.TestFramework.IgnoreAttribute('TDate and TTime are written as numbers: SQLite cannot read them back from DATE and TIME columns')]
    procedure DateAndTime_InDateColumns_KeepTheValue;
    [Test]
    procedure Accents_AreKept;
    [Test]
    procedure EmptyAndLongTexts_AreKept;
    [Test]
    procedure Limits_AreKept;
  end;

  [TestFixture]
  [Category('Database')]
  TDatabaseReadTests = class
  private
    FConnection: IConnection;
    FController: TDbController;
    procedure InsertPeople(ACount: Integer);
    function Ages(AList: TObjectList<TPerson>): string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure LoadAll_ReadsEveryRow;
    [Test]
    procedure LoadAll_Criteria_FilterTheRows;
    [Test]
    procedure Count_AboveOneFetch_IsExact;
    [Test]
    procedure Exists_ByKeyAndCriteria;
    [Test]
    procedure LoadPaged_ReadsThePage;
    [Test]
    procedure LoadPaged_FreesTheOtherPages;
    [Test]
    procedure LoadFromDataSet_ReplacesTheList;
    [Test]
    procedure QueryBuilder_FindsTheRows;
    [Test]
    procedure LoadNext_ReadsEveryPage;
    [Test]
    procedure LoadNext_RepeatedValues_AreNotSkipped;
    [Test]
    procedure LoadNext_InvalidArguments_AreRefused;
    [Test]
    procedure ExistsFieldValue_ReleasesTheQuery;
  end;

  [TestFixture]
  [Category('Database')]
  TDatabaseSoftDeleteTests = class
  private
    FConnection: IConnection;
    FController: TDbController;
    function Rows: string;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure DeleteAndRestore_KeepTheRow;
    [Test]
    procedure Reads_StillReturnTheDeletedRow;
    [Test]
    procedure Delete_WritesTheWholeEntity;
    [Test]
    procedure Restore_WithoutSoftDelete_ChangesNothing;
  end;

implementation

uses
  System.DateUtils,
  Data.DB,
  FireDAC.Stan.Intf,
  FireDAC.Comp.Client,
  Bridge.MetaData.Types,
  Bridge.Connection.Types,
  Bridge.Controller.Interfaces,
  Bridge.Controller.Helper,
  Bridge.Audit.Controller,
  Bridge.Tests.Database;

const
  // Where the default connection writes when the application has no .ini file.
  DEFAULT_DATABASE = 'database.db';
  // Accents, a Chinese character and one outside the BMP; the source stays ASCII.
  ACCENTS = 'A'#$00E7#$00E3'o '#$00C9' '#$4E2D' '#$D83D#$DE00;

var
  GHadDefaultDatabase: Boolean;

{ TCountedPerson }

constructor TCountedPerson.Create;
begin
  inherited Create;
  Inc(Alive);
end;

destructor TCountedPerson.Destroy;
begin
  Dec(Alive);
  inherited;
end;

{ TDbModel }

function TDbModel.HasValue(const ATable, AField, AValue: string): Boolean;
begin
  Result := ExistsFieldValue(ATable, AField, AValue);
end;

function TDbModel.HasValueInRow(AId: Integer; const ATable, AField, AValue: string): Boolean;
begin
  Result := ExistsFieldValueByID(AId, ATable, AField, AValue);
end;

{ TDbController }

constructor TDbController.CreateFor(AConnection: IConnection; AClass: TClass);
begin
  inherited Create(AConnection);
  FEntityClass := AClass;
end;

procedure TDbController.BeforeInsert(Sender: TObject);
begin
  if FailBeforeInsert then
    raise Exception.Create('refused by the hook');
end;

{ TDatabaseCrudTests }

procedure TDatabaseCrudTests.Setup;
begin
  FConnection := CreateTestConnection;
  CreatePersonTable(FConnection);
  FConnection.Execute('CREATE TABLE DB_CODE (CODE VARCHAR(20) PRIMARY KEY, NAME VARCHAR(10))');
  FController := TDbController.CreateFor(FConnection, TPerson);
end;

procedure TDatabaseCrudTests.TearDown;
begin
  FreeAndNil(FController);
  FConnection := nil;
end;

function TDatabaseCrudTests.InsertPerson(const AName: string; AAge: Integer): Integer;
var
  LPerson: TPerson;
begin
  LPerson := TPerson.Create;
  try
    LPerson.Name := AName;
    LPerson.Age := AAge;
    CheckSuccess(FController.Insert(LPerson));
    Result := LPerson.Id;
  finally
    LPerson.Free;
  end;
end;

function TDatabaseCrudTests.People: string;
begin
  Result := QueryText(FConnection, 'SELECT ID, NAME, AGE FROM PERSON ORDER BY ID');
end;

procedure TDatabaseCrudTests.Insert_FillsTheKeyAndSavesTheRow;
var
  LLoaded: TPerson;
begin
  Assert.AreEqual(1, InsertPerson('John Doe', 30));
  Assert.AreEqual(2, InsertPerson('Mary', 40));
  Assert.AreEqual(2, Integer(FController.GetLastId));
  CheckText('1|John Doe|30;2|Mary|40;', People);

  LLoaded := TPerson.Create;
  try
    Assert.IsTrue(FController.Load(LLoaded, 1));
    Assert.AreEqual(1, LLoaded.Id);
    CheckText('John Doe', LLoaded.Name);
    Assert.AreEqual(30, LLoaded.Age);
  finally
    LLoaded.Free;
  end;
end;

procedure TDatabaseCrudTests.Insert_OwnKey_IsRequired;
var
  LItem: TOwnKeyPerson;
begin
  LItem := TOwnKeyPerson.Create;
  try
    LItem.Name := 'a';
    Assert.IsFalse(FController.Insert(LItem).Success, 'key zero');
    LItem.Id := 7;
    CheckSuccess(FController.Insert(LItem));
    CheckText('7|a;', QueryText(FConnection, 'SELECT ID, NAME FROM PERSON'));
  finally
    LItem.Free;
  end;
end;

procedure TDatabaseCrudTests.Insert_RefusedByValidation_SavesNothing;
var
  LItem: TDbCode;
begin
  LItem := TDbCode.Create;
  try
    LItem.Code := 'A';
    Assert.IsFalse(FController.Insert(LItem).Success, 'required');
    LItem.Name := StringOfChar('x', 11);
    Assert.IsFalse(FController.Insert(LItem).Success, 'too long');
    CheckText('0;', QueryText(FConnection, 'SELECT COUNT(*) FROM DB_CODE'));
  finally
    LItem.Free;
  end;
end;

procedure TDatabaseCrudTests.Insert_RefusedByTheDatabase_ReportsAndKeepsWorking;
var
  LItem: TDbCode;
  LResult: TValidate;
begin
  LItem := TDbCode.Create;
  try
    LItem.Code := 'A';
    LItem.Name := 'first';
    CheckSuccess(FController.Insert(LItem));
    LItem.Name := 'second';
    LResult := FController.Insert(LItem);
    Assert.IsFalse(LResult.Success, 'repeated key');
    Assert.IsNotEmpty(LResult.Message);

    LItem.Code := 'B';
    CheckSuccess(FController.Insert(LItem), 'after the error');
    CheckText('A|first;B|second;', QueryText(FConnection, 'SELECT CODE, NAME FROM DB_CODE ORDER BY CODE'));
  finally
    LItem.Free;
  end;
end;

procedure TDatabaseCrudTests.Insert_HookFailure_SavesNothing;
var
  LPerson: TPerson;
  LResult: TValidate;
begin
  FController.FailBeforeInsert := True;
  LPerson := TPerson.Create;
  try
    LPerson.Name := 'a';
    LResult := FController.Insert(LPerson);
    Assert.IsFalse(LResult.Success);
    CheckText('refused by the hook', LResult.Message);
    CheckText('', People);
  finally
    LPerson.Free;
  end;
end;

procedure TDatabaseCrudTests.Load_MissingRow_LeavesTheEntityAlone;
var
  LPerson: TPerson;
begin
  InsertPerson('John', 30);
  LPerson := TPerson.Create;
  try
    LPerson.Name := 'before';
    Assert.IsFalse(FController.Load(LPerson, 99));
    CheckText('before', LPerson.Name);
    Assert.IsFalse(FController.Load(nil, 1), 'nil entity');
  finally
    LPerson.Free;
  end;
end;

procedure TDatabaseCrudTests.Load_ByEveryKeyType;
var
  LPerson: TPerson;
  LCode: TDbCode;
begin
  InsertPerson('John', 30);
  LPerson := TPerson.Create;
  LCode := TDbCode.Create;
  try
    Assert.IsTrue(FController.Load(LPerson, Int64(1)), 'Int64');
    Assert.IsTrue(FController.Load(LPerson, '1'), 'text into a numeric key');
    Assert.IsFalse(FController.Load(LPerson, 'x'), 'text that is not a number');

    LCode.Code := '007';
    LCode.Name := 'bond';
    CheckSuccess(FController.Insert(LCode));
    LCode.Name := '';
    Assert.IsTrue(FController.Load(LCode, '007'), 'text key');
    CheckText('bond', LCode.Name);
    Assert.IsFalse(FController.Load(LCode, '7'), 'the zeros are part of the key');
  finally
    LCode.Free;
    LPerson.Free;
  end;
end;

procedure TDatabaseCrudTests.Find_ReturnsTheRow;
var
  LQuery: TFDQuery;
begin
  InsertPerson('John', 30);
  InsertPerson('Mary', 40);
  LQuery := FController.Find(2);
  try
    Assert.AreEqual(1, LQuery.RecordCount);
    CheckText('Mary', LQuery.FieldByName('NAME').AsString);
  finally
    LQuery.Free;
  end;
  LQuery := FController.Find('9');
  try
    Assert.IsTrue(LQuery.IsEmpty);
  finally
    LQuery.Free;
  end;
end;

procedure TDatabaseCrudTests.Update_ChangesOnlyThatRow;
var
  LPerson: TPerson;
begin
  InsertPerson('John', 30);
  InsertPerson('Mary', 40);
  LPerson := TPerson.Create;
  try
    LPerson.Id := 1;
    LPerson.Name := 'Modified';
    LPerson.Age := 35;
    CheckSuccess(FController.Update(LPerson));
    CheckText('1|Modified|35;2|Mary|40;', People);
  finally
    LPerson.Free;
  end;
end;

procedure TDatabaseCrudTests.Update_MissingRow_ChangesNothing;
var
  LPerson: TPerson;
begin
  InsertPerson('John', 30);
  LPerson := TPerson.Create;
  try
    // The current contract does not report that no row was found.
    LPerson.Id := 99;
    LPerson.Name := 'x';
    CheckSuccess(FController.Update(LPerson), 'update');
    CheckSuccess(FController.UpdatePartial(LPerson, ['Name']), 'patch');
    CheckSuccess(FController.Delete(LPerson), 'delete');
    CheckText('1|John|30;', People);
  finally
    LPerson.Free;
  end;
end;

procedure TDatabaseCrudTests.Patch_WritesOnlyTheGivenFields;
var
  LPerson: TPerson;
begin
  InsertPerson('John', 30);
  InsertPerson('Mary', 40);
  LPerson := TPerson.Create;
  try
    LPerson.Id := 1;
    LPerson.Name := 'Patched';
    LPerson.Age := 99;
    CheckSuccess(FController.UpdatePartial(LPerson, ['Name']));
    CheckText('1|Patched|30;2|Mary|40;', People);
    CheckSuccess(FController.UpdatePartial(LPerson, ['Name', 'Age']));
    CheckText('1|Patched|99;2|Mary|40;', People);
  finally
    LPerson.Free;
  end;
end;

procedure TDatabaseCrudTests.Patch_InvalidFields_ChangeNothing;
var
  LPerson: TPerson;
begin
  InsertPerson('John', 30);
  LPerson := TPerson.Create;
  try
    LPerson.Id := 1;
    LPerson.Name := 'x';
    Assert.IsFalse(FController.UpdatePartial(LPerson, ['Name', 'Invalid']).Success, 'unknown field');
    Assert.IsFalse(FController.UpdatePartial(LPerson, ['Name', 'Id']).Success, 'key');
    Assert.IsFalse(FController.UpdatePartial(LPerson, []).Success, 'no field');
    CheckText('1|John|30;', People);
  finally
    LPerson.Free;
  end;
end;

procedure TDatabaseCrudTests.Delete_RemovesOnlyThatRow;
var
  LPerson: TPerson;
begin
  InsertPerson('John', 30);
  InsertPerson('Mary', 40);
  LPerson := TPerson.Create;
  try
    LPerson.Id := 1;
    CheckSuccess(FController.Delete(LPerson));
    CheckText('2|Mary|40;', People);
    Assert.IsFalse(FController.Load(LPerson, 1));
  finally
    LPerson.Free;
  end;
end;

procedure TDatabaseCrudTests.Save_InsertsOrUpdatesByTheKey;
var
  LPerson: TPerson;
begin
  LPerson := TPerson.Create;
  try
    LPerson.Name := 'new';
    CheckSuccess(FController.Save(LPerson));
    Assert.AreEqual(1, LPerson.Id);
    LPerson.Name := 'changed';
    CheckSuccess(FController.Save(LPerson));
    CheckText('1|changed|0;', People);
  finally
    LPerson.Free;
  end;
end;

procedure TDatabaseCrudTests.SqlInText_IsStoredAsText;
const
  PAYLOAD = 'Hacker''); DROP TABLE PERSON; --';
var
  LPerson: TPerson;
begin
  LPerson := TPerson.Create;
  try
    LPerson.Id := InsertPerson(PAYLOAD, 99);
    CheckText('1|' + PAYLOAD + '|99;', People);
    LPerson.Name := 'x'', AGE = ''1';
    LPerson.Age := 5;
    CheckSuccess(FController.Update(LPerson));
    CheckText('1|x'', AGE = ''1|5;', People);
  finally
    LPerson.Free;
  end;
end;

// A server with one connection per request may have no default connection.
procedure TDatabaseCrudTests.InjectedConnection_DoesNotOpenTheDefaultDatabase;
var
  LController: TBaseController;
begin
  LController := TDbGenericController.Create(FConnection);
  try
    Assert.IsTrue(LController.Model.Connection = FConnection);
  finally
    LController.Free;
  end;
  LController := TAuditController.Create(FConnection);
  try
    Assert.IsTrue(LController.Model.Connection = FConnection);
  finally
    LController.Free;
  end;
  Assert.IsTrue(GHadDefaultDatabase or not FileExists(DEFAULT_DATABASE), 'the default database was opened');
end;

{ TDatabaseTypeTests }

procedure TDatabaseTypeTests.Setup;
begin
  FConnection := CreateTestConnection;
  FConnection.Execute(
    'CREATE TABLE DB_TYPES (ID INTEGER PRIMARY KEY AUTOINCREMENT, QTY INTEGER, BIG BIGINT, ' +
    'AMOUNT DOUBLE, PRICE NUMERIC(18,4), ACTIVE BOOLEAN, NAME TEXT, CREATED_AT DATETIME, ' +
    'REF INTEGER, ID_PARENT INTEGER, ID_BIG_PARENT BIGINT)');
  FConnection.Execute(
    'CREATE TABLE DB_DATES (ID INTEGER PRIMARY KEY AUTOINCREMENT, DAY REAL, HOUR REAL)');
  FController := TBaseController.Create(FConnection);
end;

procedure TDatabaseTypeTests.TearDown;
begin
  FreeAndNil(FController);
  FConnection := nil;
end;

procedure TDatabaseTypeTests.Fill(AItem: TDbTypes);
begin
  AItem.Qty := -12;
  AItem.Big := 9007199254740993;
  AItem.Amount := 1234.5678;
  AItem.Price := 19.99;
  AItem.Active := True;
  AItem.Name := 'text';
  AItem.CreatedAt := EncodeDateTime(2026, 12, 31, 13, 45, 59, 0);
  AItem.Ref := 77;
  AItem.IdParent := 5;
  AItem.IdBigParent := 5000000000;
end;

procedure TDatabaseTypeTests.CheckSaved(AId: Integer; const AMessage: string);
var
  LItem: TDbTypes;
begin
  LItem := TDbTypes.Create;
  try
    Assert.IsTrue(FController.Load(LItem, AId), AMessage);
    Assert.AreEqual(-12, LItem.Qty, AMessage);
    Assert.IsTrue(LItem.Big = 9007199254740993, AMessage + ' Big ' + LItem.Big.ToString);
    Assert.IsTrue(Abs(LItem.Amount - 1234.5678) < 0.0000001, AMessage + ' Amount');
    Assert.IsTrue(LItem.Price = StrToCurr('19.99', TFormatSettings.Invariant), AMessage + ' Price');
    Assert.IsTrue(LItem.Active, AMessage + ' Active');
    CheckText('text', LItem.Name, AMessage);
    CheckText('2026-12-31 13:45:59', FormatDateTime('yyyy-mm-dd hh:nn:ss', LItem.CreatedAt), AMessage);
    Assert.AreEqual(77, Integer(LItem.Ref), AMessage);
    Assert.AreEqual(5, LItem.IdParent, AMessage);
    Assert.IsTrue(LItem.IdBigParent = 5000000000, AMessage + ' IdBigParent');
  finally
    LItem.Free;
  end;
end;

procedure TDatabaseTypeTests.InsertAndUpdate_KeepEveryType;
var
  LItem: TDbTypes;
begin
  LItem := TDbTypes.Create;
  try
    Fill(LItem);
    CheckSuccess(FController.Insert(LItem), 'insert');
    CheckSaved(LItem.Id, 'insert');

    LItem.Id := 0;
    LItem.Qty := 1;
    LItem.Name := 'other';
    LItem.Active := False;
    CheckSuccess(FController.Insert(LItem), 'second insert');
    Fill(LItem);
    CheckSuccess(FController.Update(LItem), 'update');
    CheckSaved(LItem.Id, 'update');
  finally
    LItem.Free;
  end;
end;

procedure TDatabaseTypeTests.Batches_KeepEveryType;
var
  LList: TObjectList<TDbTypes>;
begin
  LList := TObjectList<TDbTypes>.Create(True);
  try
    // The first row has other values and nulls: it must not set the types.
    LList.Add(TDbTypes.Create);
    LList.Add(TDbTypes.Create);
    Fill(LList[1]);
    CheckSuccess(FController.InsertBatch<TDbTypes>(LList), 'insert');
    CheckSaved(2, 'insert');
    CheckText('<null>|<null>|<null>;',
      QueryText(FConnection, 'SELECT REF, ID_PARENT, ID_BIG_PARENT FROM DB_TYPES WHERE ID = 1'));

    LList[0].Id := 1;
    LList[1].Id := 2;
    Fill(LList[0]);
    LList[1].Ref := Null;
    LList[1].Name := '';
    LList[1].IdParent := 0;
    CheckSuccess(FController.UpdateBatch<TDbTypes>(LList), 'update');
    CheckSaved(1, 'update');
    CheckText('<null>|<null>|;',
      QueryText(FConnection, 'SELECT REF, ID_PARENT, NAME FROM DB_TYPES WHERE ID = 2'));
  finally
    LList.Free;
  end;
end;

procedure TDatabaseTypeTests.Nulls_AreNullInTheDatabase;
var
  LItem: TDbTypes;
begin
  LItem := TDbTypes.Create;
  try
    LItem.Ref := Null;
    CheckSuccess(FController.Insert(LItem));
    CheckText('<null>|<null>|<null>|0;',
      QueryText(FConnection, 'SELECT REF, ID_PARENT, ID_BIG_PARENT, QTY FROM DB_TYPES'));

    LItem.Ref := 3;
    LItem.IdParent := 3;
    LItem.IdBigParent := 3;
    Assert.IsTrue(FController.Load(LItem, 1));
    Assert.IsTrue(VarIsNull(LItem.Ref), 'Variant');
    Assert.AreEqual(0, LItem.IdParent);
    Assert.IsTrue(LItem.IdBigParent = 0);
  finally
    LItem.Free;
  end;
end;

procedure TDatabaseTypeTests.Nulls_CanReplaceAValue;
const
  SELECT_NULLS = 'SELECT REF, ID_PARENT, QTY FROM DB_TYPES ORDER BY ID';
var
  LItem: TDbTypes;
begin
  LItem := TDbTypes.Create;
  try
    Fill(LItem);
    CheckSuccess(FController.Insert(LItem));
    CheckSuccess(FController.Insert(LItem));
    LItem.Ref := Null;
    LItem.IdParent := 0;
    LItem.Id := 1;
    CheckSuccess(FController.Update(LItem));
    LItem.Id := 2;
    CheckSuccess(FController.UpdatePartial(LItem, ['Ref', 'IdParent']));
    CheckText('<null>|<null>|-12;<null>|<null>|-12;', QueryText(FConnection, SELECT_NULLS));
  finally
    LItem.Free;
  end;
end;

procedure TDatabaseTypeTests.DateTime_IsStoredAsDate;
var
  LItem: TDbTypes;
begin
  LItem := TDbTypes.Create;
  try
    Fill(LItem);
    CheckSuccess(FController.Insert(LItem));
    // The functions of SQLite understand it, so filters by date work.
    CheckText('2026-12-31 13:45:59;',
      QueryText(FConnection, 'SELECT CAST(datetime(CREATED_AT) AS TEXT) FROM DB_TYPES'));
  finally
    LItem.Free;
  end;
end;

procedure TDatabaseTypeTests.DateTime_InTheCursor_ReadsEveryPage(ADescending: Boolean; const AExpected: string);
var
  LItem, LLast: TDbTypes;
  LList: TObjectList<TDbTypes>;
  LIds: string;
  I: Integer;
begin
  LItem := TDbTypes.Create;
  LList := TObjectList<TDbTypes>.Create;
  LLast := nil;
  try
    for I := 1 to 3 do
    begin
      Fill(LItem);
      LItem.CreatedAt := EncodeDateTime(2026, I, 31 - I * 3, 13, 45, 59, 0);
      CheckSuccess(FController.Insert(LItem));
    end;

    LIds := '';
    for I := 1 to 4 do
    begin
      LList.Clear;
      CheckSuccess(FController.LoadNext<TDbTypes>(LList, LLast, 1,
        [TOrderByItem.Create('CreatedAt', ADescending)]));
      if LList.Count = 0 then
        Break;
      LIds := LIds + LList[0].Id.ToString + ';';
      LLast.Free;
      LLast := LList.Extract(LList[0]);
    end;
    CheckText(AExpected, LIds);
  finally
    LLast.Free;
    LList.Free;
    LItem.Free;
  end;
end;

procedure TDatabaseTypeTests.CheckDates(AId: Integer; const AMessage: string);
var
  LItem: TDbDates;
begin
  LItem := TDbDates.Create;
  try
    Assert.IsTrue(FController.Load(LItem, AId), AMessage);
    CheckText('2026-12-31', FormatDateTime('yyyy-mm-dd', LItem.Day), AMessage);
    CheckText('13:45:59', FormatDateTime('hh:nn:ss', LItem.Hour), AMessage);
  finally
    LItem.Free;
  end;
end;

// REAL is the column that CreateTable creates for TDate and TTime.
procedure TDatabaseTypeTests.DateAndTime_KeepTheValue;
var
  LItem: TDbDates;
begin
  LItem := TDbDates.Create;
  try
    LItem.Day := EncodeDate(2026, 12, 31);
    LItem.Hour := EncodeTime(13, 45, 59, 0);
    CheckSuccess(FController.Insert(LItem));
    CheckDates(LItem.Id, 'insert ' +
      QueryText(FConnection, 'SELECT typeof(DAY), typeof(HOUR) FROM DB_DATES'));
    CheckSuccess(FController.Update(LItem));
    CheckDates(LItem.Id, 'update');
  finally
    LItem.Free;
  end;
end;

procedure TDatabaseTypeTests.DateAndTime_InBatches_KeepTheValue;
var
  LList: TObjectList<TDbDates>;
begin
  LList := TObjectList<TDbDates>.Create(True);
  try
    LList.Add(TDbDates.Create);
    LList[0].Day := EncodeDate(2026, 12, 31);
    LList[0].Hour := EncodeTime(13, 45, 59, 0);
    CheckSuccess(FController.InsertBatch<TDbDates>(LList));
    CheckDates(1, 'insert');
    LList[0].Id := 1;
    CheckSuccess(FController.UpdateBatch<TDbDates>(LList));
    CheckDates(1, 'update');
  finally
    LList.Free;
  end;
end;

procedure TDatabaseTypeTests.DateAndTime_InDateColumns_KeepTheValue;
begin
  FConnection.Execute('DROP TABLE DB_DATES');
  FConnection.Execute(
    'CREATE TABLE DB_DATES (ID INTEGER PRIMARY KEY AUTOINCREMENT, DAY DATE, HOUR TIME)');
  DateAndTime_KeepTheValue;
end;

procedure TDatabaseTypeTests.Accents_AreKept;
var
  LQuery: TFDQuery;
  LItem: TDbTypes;
  LCriteria: TList<TCriterion>;
  LList: TObjectList<TDbTypes>;
begin
  LItem := TDbTypes.Create;
  LCriteria := TList<TCriterion>.Create;
  LList := TObjectList<TDbTypes>.Create(True);
  try
    LItem.Name := ACCENTS;
    CheckSuccess(FController.Insert(LItem));
    CheckSuccess(FController.Update(LItem));
    // UTF-8 in the file, not only the same text back.
    CheckText('41C3A7C3A36F20C38920E4B8AD20F09F9880;',
      QueryText(FConnection, 'SELECT hex(NAME) FROM DB_TYPES'));
    LItem.Name := '';
    Assert.IsTrue(FController.Load(LItem, 1));
    CheckText(ACCENTS, LItem.Name);

    LCriteria.Add(TCriterion.Create('NAME', coEqual, ACCENTS));
    Assert.IsTrue(FController.LoadAll<TDbTypes>(LList, LCriteria), 'filter');
    Assert.AreEqual(1, LList.Count);

    LQuery := FConnection.Find('DB_TYPES', LCriteria);
    try
      Assert.IsFalse(LQuery.IsEmpty, 'Find by table');
    finally
      LQuery.Free;
    end;
  finally
    LList.Free;
    LCriteria.Free;
    LItem.Free;
  end;
end;

procedure TDatabaseTypeTests.EmptyAndLongTexts_AreKept;
var
  LItem: TDbTypes;
  LList: TObjectList<TDbTypes>;
begin
  LItem := TDbTypes.Create;
  LList := TObjectList<TDbTypes>.Create(True);
  try
    CheckSuccess(FController.Insert(LItem));
    CheckText('text|0;', QueryText(FConnection, 'SELECT typeof(NAME), length(NAME) FROM DB_TYPES'));
    LItem.Name := StringOfChar('x', 40000);
    CheckSuccess(FController.Update(LItem));
    Assert.IsTrue(FController.Load(LItem, 1));
    Assert.AreEqual(40000, Length(LItem.Name));

    // In a batch the first row does not limit the others.
    LList.Add(TDbTypes.Create);
    LList.Add(TDbTypes.Create);
    LList.Add(TDbTypes.Create);
    LList[1].Name := 'ab';
    LList[2].Name := StringOfChar('y', 40000);
    CheckSuccess(FController.InsertBatch<TDbTypes>(LList));
    CheckText('0;2;40000;',
      QueryText(FConnection, 'SELECT length(NAME) FROM DB_TYPES WHERE ID > 1 ORDER BY ID'));
  finally
    LList.Free;
    LItem.Free;
  end;
end;

procedure TDatabaseTypeTests.Limits_AreKept;
var
  LItem: TDbTypes;
  LLoaded: TDbTypes;
begin
  LItem := TDbTypes.Create;
  LLoaded := TDbTypes.Create;
  try
    LItem.Qty := Low(Integer);
    LItem.Big := High(Int64);
    LItem.Price := -0.0001;
    LItem.CreatedAt := EncodeDateTime(1899, 12, 29, 6, 0, 0, 0);
    CheckSuccess(FController.Insert(LItem));
    Assert.IsTrue(FController.Load(LLoaded, 1));
    Assert.IsTrue(LLoaded.Qty = Low(Integer), 'Integer');
    Assert.IsTrue(LLoaded.Big = High(Int64), 'Int64');
    Assert.IsTrue(LLoaded.Price = LItem.Price, 'Currency ' + CurrToStr(LLoaded.Price));
    CheckText('1899-12-29 06:00:00', FormatDateTime('yyyy-mm-dd hh:nn:ss', LLoaded.CreatedAt));
  finally
    LLoaded.Free;
    LItem.Free;
  end;
end;

{ TDatabaseReadTests }

procedure TDatabaseReadTests.Setup;
begin
  FConnection := CreateTestConnection;
  CreatePersonTable(FConnection);
  FController := TDbController.CreateFor(FConnection, TPerson);
end;

procedure TDatabaseReadTests.TearDown;
begin
  FreeAndNil(FController);
  FConnection := nil;
end;

// Person_1 has age 21, Person_2 has 22 and so on.
procedure TDatabaseReadTests.InsertPeople(ACount: Integer);
var
  I: Integer;
begin
  FConnection.StartTransaction;
  for I := 1 to ACount do
    FConnection.Execute(Format('INSERT INTO PERSON (NAME, AGE) VALUES (''Person_%d'', %d)', [I, 20 + I]));
  FConnection.Commit;
end;

function TDatabaseReadTests.Ages(AList: TObjectList<TPerson>): string;
var
  LPerson: TPerson;
begin
  Result := '';
  for LPerson in AList do
    Result := Result + LPerson.Age.ToString + ';';
end;

procedure TDatabaseReadTests.LoadAll_ReadsEveryRow;
var
  LList: TObjectList<TPerson>;
begin
  LList := TObjectList<TPerson>.Create(True);
  try
    Assert.IsFalse(FController.LoadAll<TPerson>(LList, nil), 'empty table');
    InsertPeople(120);
    Assert.IsTrue(FController.LoadAll<TPerson>(LList, nil));
    Assert.AreEqual(120, LList.Count);
    CheckText('Person_1', LList[0].Name);
    CheckText('Person_120', LList[119].Name);
    Assert.AreEqual(120, LList[119].Id);
  finally
    LList.Free;
  end;
end;

procedure TDatabaseReadTests.LoadAll_Criteria_FilterTheRows;
var
  LList: TObjectList<TPerson>;
  LCriteria: TList<TCriterion>;

  procedure Check(const AExpected: string; const ACriterion: TCriterion);
  begin
    LList.Clear;
    LCriteria.Clear;
    LCriteria.Add(ACriterion);
    FController.LoadAll<TPerson>(LList, LCriteria);
    CheckText(AExpected, Ages(LList), ACriterion.SQLOperator);
  end;

begin
  InsertPeople(5);
  FConnection.Execute('INSERT INTO PERSON (NAME, AGE) VALUES (NULL, 50)');
  LCriteria := TList<TCriterion>.Create;
  LList := TObjectList<TPerson>.Create(True);
  try
    Check('23;', TCriterion.Create('AGE', coEqual, 23));
    Check('21;22;24;25;50;', TCriterion.Create('AGE', coNotEqual, 23));
    Check('25;50;', TCriterion.Create('AGE', coGreaterEqual, 25));
    Check('21;', TCriterion.Create('AGE', coLess, 22));
    Check('22;23;24;', TCriterion.Create('AGE', coBetween, 22, 24));
    Check('24;', TCriterion.Create('NAME', coLike, 'son_4'));
    Check('50;', TCriterion.Create('NAME', coIsNull, Null));
    Check('21;22;23;24;25;', TCriterion.Create('NAME', coIsNotNull, Null));

    LList.Clear;
    LCriteria.Clear;
    LCriteria.Add(TCriterion.Create('AGE', coEqual, 21));
    LCriteria.Add(TCriterion.Create('NAME', coEqual, 'Person_3', loOR));
    FController.LoadAll<TPerson>(LList, LCriteria);
    CheckText('21;23;', Ages(LList), 'OR');
  finally
    LList.Free;
    LCriteria.Free;
  end;
end;

procedure TDatabaseReadTests.Count_AboveOneFetch_IsExact;
var
  LCriteria: TList<TCriterion>;
begin
  Assert.AreEqual(0, FController.Count<TPerson>);
  InsertPeople(120);
  LCriteria := TList<TCriterion>.Create;
  try
    LCriteria.Add(TCriterion.Create('AGE', coGreater, 40));
    // FireDAC brings 50 rows at a time.
    Assert.AreEqual(120, FController.Count<TPerson>, 'all');
    Assert.AreEqual(100, FController.Count<TPerson>(LCriteria), 'filtered');
  finally
    LCriteria.Free;
  end;
end;

procedure TDatabaseReadTests.Exists_ByKeyAndCriteria;
var
  LCriteria: TList<TCriterion>;
begin
  InsertPeople(2);
  LCriteria := TList<TCriterion>.Create;
  try
    Assert.IsTrue(FController.Exists<TPerson>(Variant(2)));
    Assert.IsFalse(FController.Exists<TPerson>(Variant(3)));
    LCriteria.Add(TCriterion.Create('NAME', coEqual, 'Person_1'));
    Assert.IsTrue(FController.Exists<TPerson>(LCriteria));
    LCriteria.Add(TCriterion.Create('AGE', coEqual, 22));
    Assert.IsFalse(FController.Exists<TPerson>(LCriteria));
  finally
    LCriteria.Free;
  end;
end;

procedure TDatabaseReadTests.LoadPaged_ReadsThePage;
var
  LList: TObjectList<TPerson>;
  LPage: TPaginationResult;
begin
  InsertPeople(7);
  LList := TObjectList<TPerson>.Create(True);
  try
    LPage := FController.LoadPaged<TPerson>(LList, 1, 3);
    CheckText('21;22;23;', Ages(LList));
    Assert.AreEqual(7, LPage.TotalRecords);
    Assert.AreEqual(3, LPage.TotalPages);
    Assert.IsTrue(LPage.HasNextPage);
    Assert.IsFalse(LPage.HasPreviousPage);
    LPage := FController.LoadPaged<TPerson>(LList, 3, 3);
    CheckText('27;', Ages(LList), 'last page');
    Assert.IsFalse(LPage.HasNextPage);
    FController.LoadPaged<TPerson>(LList, 4, 3);
    CheckText('', Ages(LList), 'after the last page');
  finally
    LList.Free;
  end;
end;

procedure TDatabaseReadTests.LoadPaged_FreesTheOtherPages;
var
  LList: TObjectList<TCountedPerson>;
begin
  InsertPeople(7);
  TCountedPerson.Alive := 0;
  LList := TObjectList<TCountedPerson>.Create(True);
  try
    FController.LoadPaged<TCountedPerson>(LList, 2, 3);
    Assert.AreEqual(3, LList.Count);
    Assert.AreEqual(3, TCountedPerson.Alive, 'objects in memory');
  finally
    LList.Free;
  end;
end;

procedure TDatabaseReadTests.LoadFromDataSet_ReplacesTheList;
var
  LTable: TFDMemTable;
  LList: TObjectList<TPerson>;
begin
  LTable := TFDMemTable.Create(nil);
  LList := TObjectList<TPerson>.Create(True);
  try
    // Without the ID column: a query may bring only some of them.
    LTable.FieldDefs.Add('NAME', ftString, 100);
    LTable.FieldDefs.Add('AGE', ftInteger);
    LTable.CreateDataSet;
    Assert.IsFalse(FController.LoadFromDataSet<TPerson>(LList, LTable), 'empty');

    LTable.AppendRecord(['Person_A', 25]);
    LTable.AppendRecord(['Person_B', Null]);
    LList.Add(TPerson.Create);
    Assert.IsTrue(FController.LoadFromDataSet<TPerson>(LList, LTable));
    CheckText('25;0;', Ages(LList));
    CheckText('Person_B', LList[1].Name);
    Assert.IsFalse(FController.LoadFromDataSet<TPerson>(LList, nil), 'nil');
  finally
    LList.Free;
    LTable.Free;
  end;
end;

procedure TDatabaseReadTests.QueryBuilder_FindsTheRows;

  procedure Check(const AExpected: string; ABuilder: IQueryBuilder);
  var
    LQuery: TFDQuery;
    LList: TObjectList<TPerson>;
  begin
    LList := TObjectList<TPerson>.Create(True);
    LQuery := ABuilder.Execute;
    try
      FController.LoadFromDataSet<TPerson>(LList, LQuery);
      CheckText(AExpected, Ages(LList));
    finally
      LQuery.Free;
      LList.Free;
    end;
  end;

begin
  FConnection.Execute('INSERT INTO PERSON (NAME, AGE) VALUES (''Alice'', 20), (''Bob'', 30), (''Charlie'', 40)');

  Check('30;', FController.Find.Where('AGE', 30));
  Check('30;40;', FController.Find.Where('AGE >', 25));
  Check('30;', FController.Find.Where('AGE >', 20).And_.Where('AGE <', 40));
  Check('20;40;', FController.Find.Where('NAME', 'Alice').Or_.Where('NAME', 'Charlie'));
  Check('20;30;', FController.Find.Where('NAME', 'Alice').Or_
    .BeginGroup.Where('AGE', 30).And_.Where('NAME', 'Bob').EndGroup);
  Check('40;', FController.Find.OrderBy('AGE', True).Limit(1));
  Check('40;', FController.Find.Where('AGE >', 25).And_
    .BeginGroup.Where('NAME LIKE', '%arl%').EndGroup);
  Check('20;30;40;', FController.Find<TPerson>);
  Check('', FController.Find.Where('NAME', 'Nobody'));
end;

procedure TDatabaseReadTests.LoadNext_ReadsEveryPage;
var
  LList: TObjectList<TPerson>;
  LLast: TPerson;
  LPage: Integer;
begin
  InsertPeople(12);
  LList := TObjectList<TPerson>.Create(True);
  try
    LLast := nil;
    for LPage := 1 to 4 do
    begin
      CheckSuccess(FController.LoadNext<TPerson>(LList, LLast, 5,
        [TOrderByItem.Create('Id', True)]));
      LLast := LList.Last;
    end;
    // The fourth page is empty.
    CheckText('32;31;30;29;28;27;26;25;24;23;22;21;', Ages(LList));
  finally
    LList.Free;
  end;
end;

procedure TDatabaseReadTests.LoadNext_RepeatedValues_AreNotSkipped;
var
  LList: TObjectList<TPerson>;
  LLast: TPerson;
  LCriteria: TList<TCriterion>;
  LIds: string;
begin
  FConnection.Execute('INSERT INTO PERSON (NAME, AGE) VALUES ' +
    '(''a'', 2), (''b'', 1), (''a'', 2), (''b'', 1), (''a'', 2), (''c'', 1)');
  LCriteria := TList<TCriterion>.Create;
  LList := TObjectList<TPerson>.Create(True);
  try
    LCriteria.Add(TCriterion.Create('NAME', coNotEqual, 'c'));
    LLast := nil;
    LIds := '';
    repeat
      CheckSuccess(FController.LoadNext<TPerson>(LList, LLast, 2,
        [TOrderByItem.Create('Age')], LCriteria));
      if (LLast <> nil) and (LList.Last = LLast) then
        Break;
      LLast := LList.Last;
    until LList.Count > 10;
    for LLast in LList do
      LIds := LIds + LLast.Id.ToString + ';';
    CheckText('2;4;1;3;5;', LIds);
  finally
    LList.Free;
    LCriteria.Free;
  end;
end;

procedure TDatabaseReadTests.LoadNext_InvalidArguments_AreRefused;
var
  LList: TObjectList<TPerson>;
begin
  LList := TObjectList<TPerson>.Create(True);
  try
    Assert.IsFalse(FController.LoadNext<TPerson>(nil, nil, 5, []).Success, 'list');
    Assert.IsFalse(FController.LoadNext<TPerson>(LList, nil, 0, []).Success, 'page size');
  finally
    LList.Free;
  end;
end;

procedure TDatabaseReadTests.ExistsFieldValue_ReleasesTheQuery;
var
  LModel: TDbModel;
begin
  InsertPeople(2);
  LModel := TDbModel.Create(FConnection);
  try
    Assert.IsTrue(LModel.HasValue('PERSON', 'age', '21'));
    Assert.IsFalse(LModel.HasValue('PERSON', 'age', '99'));
    Assert.IsTrue(LModel.HasValueInRow(1, 'PERSON', 'age', '21'));
    Assert.IsFalse(LModel.HasValueInRow(2, 'PERSON', 'age', '21'));
    Assert.AreEqual(0, FConnection.getConnection.DataSetCount, 'open queries');
  finally
    LModel.Free;
  end;
end;

{ TDatabaseSoftDeleteTests }

procedure TDatabaseSoftDeleteTests.Setup;
begin
  FConnection := CreateTestConnection;
  CreatePersonTable(FConnection);
  CreateSoftDeletePersonTable(FConnection);
  FConnection.Execute('INSERT INTO PERSON_SOFT (NAME, IS_DELETED) VALUES (''a'', 0), (''b'', 0)');
  FController := TDbController.CreateFor(FConnection, TSoftDeletePerson);
end;

procedure TDatabaseSoftDeleteTests.TearDown;
begin
  FreeAndNil(FController);
  FConnection := nil;
end;

function TDatabaseSoftDeleteTests.Rows: string;
begin
  Result := QueryText(FConnection, 'SELECT ID, NAME, IS_DELETED FROM PERSON_SOFT ORDER BY ID');
end;

procedure TDatabaseSoftDeleteTests.DeleteAndRestore_KeepTheRow;
var
  LPerson: TSoftDeletePerson;
begin
  LPerson := TSoftDeletePerson.Create;
  try
    Assert.IsTrue(FController.Load(LPerson, 1));
    CheckSuccess(FController.Delete(LPerson));
    Assert.AreEqual(1, LPerson.IsDeleted, 'the entity follows the row');
    CheckText('1|a|1;2|b|0;', Rows);
    CheckSuccess(FController.Restore(LPerson));
    Assert.AreEqual(0, LPerson.IsDeleted);
    CheckText('1|a|0;2|b|0;', Rows);
  finally
    LPerson.Free;
  end;
end;

// The current contract: the application filters the deleted rows.
procedure TDatabaseSoftDeleteTests.Reads_StillReturnTheDeletedRow;
var
  LPerson: TSoftDeletePerson;
  LList: TObjectList<TSoftDeletePerson>;
  LCriteria: TList<TCriterion>;
  LQuery: TFDQuery;
begin
  LPerson := TSoftDeletePerson.Create;
  LList := TObjectList<TSoftDeletePerson>.Create(True);
  LCriteria := TList<TCriterion>.Create;
  try
    Assert.IsTrue(FController.Load(LPerson, 1));
    CheckSuccess(FController.Delete(LPerson));

    Assert.IsTrue(FController.Load(LPerson, 1), 'Load');
    FController.LoadAll<TSoftDeletePerson>(LList, nil);
    Assert.AreEqual(2, LList.Count, 'LoadAll');
    Assert.AreEqual(2, FController.Count<TSoftDeletePerson>, 'Count');
    LQuery := FController.Find.Where('IS_DELETED', 0).Execute;
    try
      Assert.AreEqual(1, LQuery.RecordCount, 'filter in the query builder');
    finally
      LQuery.Free;
    end;

    LList.Clear;
    LCriteria.Add(TCriterion.Create('IS_DELETED', coEqual, 0));
    CheckSuccess(FController.LoadNext<TSoftDeletePerson>(LList, nil, 10, [], LCriteria));
    Assert.AreEqual(1, LList.Count, 'filter in the cursor');
    CheckText('b', LList[0].Name);
  finally
    LCriteria.Free;
    LList.Free;
    LPerson.Free;
  end;
end;

// The current contract: load the entity before deleting it.
procedure TDatabaseSoftDeleteTests.Delete_WritesTheWholeEntity;
var
  LPerson: TSoftDeletePerson;
begin
  LPerson := TSoftDeletePerson.Create;
  try
    LPerson.Id := 1;
    CheckSuccess(FController.Delete(LPerson));
    CheckText('1||1;2|b|0;', Rows);
  finally
    LPerson.Free;
  end;
end;

procedure TDatabaseSoftDeleteTests.Restore_WithoutSoftDelete_ChangesNothing;
var
  LPerson: TPerson;
begin
  FConnection.Execute('INSERT INTO PERSON (NAME, AGE) VALUES (''a'', 1)');
  LPerson := TPerson.Create;
  try
    LPerson.Id := 1;
    CheckSuccess(FController.Restore(LPerson));
    CheckText('1|a|1;', QueryText(FConnection, 'SELECT ID, NAME, AGE FROM PERSON'));
  finally
    LPerson.Free;
  end;
end;

initialization
  GHadDefaultDatabase := FileExists(DEFAULT_DATABASE);
  TDUnitX.RegisterTestFixture(TDatabaseCrudTests);
  TDUnitX.RegisterTestFixture(TDatabaseTypeTests);
  TDUnitX.RegisterTestFixture(TDatabaseReadTests);
  TDUnitX.RegisterTestFixture(TDatabaseSoftDeleteTests);

end.
