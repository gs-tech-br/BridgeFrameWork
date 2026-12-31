unit Bridge.Tests.SqlGenerator;

// SQL text and parameters of INSERT, UPDATE, PATCH, DELETE, criteria and cursor.
// The commands are only generated, never executed: no database. The page limit
// depends on the database and is left out of the comparisons.

interface

uses
  DUnitX.TestFramework,
  Bridge.Connection.Types,
  Bridge.Connection.Generator.Interfaces,
  Bridge.MetaData.Attributes,
  Bridge.MetaData.ScriptGenerator;

type
  [Entity('SQL_ITEM')]
  TSqlItem = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME', 50)]
    FName: string;
    [Column('QTY')]
    FQuantity: Integer;
    [Column('PRICE')]
    FPrice: Double;
  public
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property Quantity: Integer read FQuantity write FQuantity;
    property Price: Double read FPrice write FPrice;
  end;

  [Entity('SQL_STOCK')]
  TSqlStock = class
  private
    [Id(False)]
    [Column('STOCK_ID')]
    FId: Int64;
    [CompositeKey]
    [Column('COMPANY_ID')]
    FIdCompany: Integer;
    [Column('BALANCE')]
    FBalance: Integer;
  public
    property Id: Int64 read FId write FId;
    property IdCompany: Integer read FIdCompany write FIdCompany;
    property Balance: Integer read FBalance write FBalance;
  end;

  [Entity('SQL_NO_KEY')]
  TSqlNoKey = class
  private
    [Column('NAME')]
    FName: string;
  public
    property Name: string read FName write FName;
  end;

  // The key of the company, without the key of the row.
  [Entity('SQL_COMPANY_ITEM')]
  TSqlCompanyItem = class
  private
    [CompositeKey]
    [Column('COMPANY_ID')]
    FIdCompany: Integer;
    [Column('NAME')]
    FName: string;
  public
    property IdCompany: Integer read FIdCompany write FIdCompany;
    property Name: string read FName write FName;
  end;

  [Entity('SQL_EVENT')]
  TSqlEvent = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Int64;
    [Column('ACTIVE')]
    FActive: Boolean;
    [Column('TOTAL')]
    FTotal: Currency;
    [Column('HAPPENED_AT')]
    FHappenedAt: TDateTime;
    [Column('STARTS_AT')]
    FStartsAt: TTime;
  public
    property Id: Int64 read FId write FId;
    property Active: Boolean read FActive write FActive;
    property Total: Currency read FTotal write FTotal;
    property HappenedAt: TDateTime read FHappenedAt write FHappenedAt;
    property StartsAt: TTime read FStartsAt write FStartsAt;
  end;

  // Same class name as the one in Bridge.Tests.MetaData.
  [Entity('SAME_NAME_SQL')]
  TSameNameItem = class
  private
    FPadding: Int64;
    [Id(True)]
    [Column('SQL_ID')]
    FId: Integer;
  public
    property Padding: Int64 read FPadding write FPadding;
    property Id: Integer read FId write FId;
  end;

  TSqlTestBase = class
  protected
    FScripts: TMetaDataScriptGenerator;
    FItem: TSqlItem;
    FStock: TSqlStock;
    FGenerator: ISQLGenerator;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
  end;

  [TestFixture]
  TSqlWriteTests = class(TSqlTestBase)
  private
    procedure CheckCommand(const ACommand: TDBCommand; const ASQL, AParams: string);
    procedure CheckPatchRefused(const AFields: TArray<string>; const AMessage: string);
  public
    [Test]
    procedure Insert_AutoIncrement_LeavesTheKeyOut;
    [Test]
    procedure Insert_CompositeKey_WritesBothKeys;
    [Test]
    procedure Insert_ReturnsTheKey_InTheSyntaxOfTheDatabase;
    [Test]
    procedure Insert_OwnKey_DoesNotReturnTheKey;
    [Test]
    procedure Update_LeavesTheKeysOutOfSet;
    [Test]
    procedure Delete_UsesOnlyTheKeys;

    [Test]
    procedure Patch_WritesOnlyTheGivenFields;
    [Test]
    procedure Patch_CompositeKey_IsInWhere;
    [Test]
    procedure Patch_RefusedFields_Raise;
    [Test]
    procedure Patch_SQLServer_QuotesTheTableLikeUpdate;

    [Test]
    procedure WithoutKey_UpdateDeleteAndPatch_Raise;
    [Test]
    procedure CompositeKeyWithoutId_UpdateDeleteAndPatch_Raise;
    [Test]
    procedure CompositeKeyWithoutId_InsertAndRead_Work;
    [Test]
    procedure NilObject_Raises;
    [Test]
    procedure Values_NeverGoIntoTheText;
    [Test]
    procedure CreateTable_DescribesTheColumns;
  end;

  [TestFixture]
  TSqlSelectTests = class(TSqlTestBase)
  private
    procedure CheckSelect(const ACriteria: TArray<TCriterion>; const AWhere, AParams: string);
    function CursorSelect(AClass: TClass; ALastItem: TObject; const AOrderBy: TArray<TOrderByItem>;
      const ACriteria: TArray<TCriterion>): TCursorSelectResult;
    procedure CheckCursor(const AResult: TCursorSelectResult; const ASQL, AParams: string);
    procedure CheckInRefused(const AColumn: string; const AValue: Variant);
    function InParams(AClass: TClass; const AColumn: string; const AValue: Variant): TParamValues;
    procedure CheckInTypes(AClass: TClass; const AColumn: string; const AValue: Variant;
      const ATypes: TArray<TVarType>);
  public
    [Test]
    procedure Select_WithoutCriteria;
    [Test]
    [TestCase('Equal', 'coEqual,=')]
    [TestCase('Greater', 'coGreater,>')]
    [TestCase('Less', 'coLess,<')]
    [TestCase('NotEqual', 'coNotEqual,<>')]
    [TestCase('Like', 'coLike,LIKE')]
    [TestCase('GreaterEqual', 'coGreaterEqual,>=')]
    [TestCase('LessEqual', 'coLessEqual,<=')]
    procedure Select_Operator_UsesAParameter(AOperator: TComparisonOperator; const ASQL: string);
    [Test]
    procedure Select_Between_UsesTwoParameters;
    [Test]
    procedure Select_NullChecks_HaveNoParameter;
    [Test]
    procedure Select_Group_KeepsTheParentheses;
    [Test]
    procedure Select_OrderBy_UsesTheColumn;
    [Test]
    procedure Select_Value_NeverGoesIntoTheText;
    [Test]
    procedure Select_NilClass_Raises;

    [Test]
    procedure In_Array_UsesOneParameterPerValue;
    [Test]
    procedure In_Text_IsSplitAtTheCommas;
    [Test]
    procedure In_QuotedText_KeepsCommasAndSpaces;
    [Test]
    procedure In_SingleValue_UsesOneParameter;
    [Test]
    procedure In_WithoutValues_FindsNothing;
    [Test]
    procedure In_InvalidText_Raises;
    [Test]
    procedure In_Value_NeverGoesIntoTheText;
    [Test]
    procedure In_Group_HasNoRepeatedParameter;
    [Test]
    procedure In_Parameters_FollowTheTypeOfTheColumn;
    [Test]
    procedure In_UnknownColumn_FollowsTheQuotes;
    [Test]
    procedure In_Cursor_UsesOneParameterPerValue;

    [Test]
    procedure Cursor_FirstPage_HasNoWhere;
    [Test]
    procedure Cursor_NextPage_ComparesOrderAndKey;
    [Test]
    procedure Cursor_CompositeKey_ComesBeforeTheKey;
    [Test]
    procedure Cursor_Parameters_KeepTheTypeOfTheirColumn;
    [Test]
    procedure Cursor_FiltersWithOr_StayTogether;
    [Test]
    procedure Cursor_Value_NeverGoesIntoTheText;
    [Test]
    procedure Cursor_UnknownOrder_Raises;
    [Test]
    procedure Cursor_NilClass_Raises;
  end;

implementation

uses
  System.SysUtils,
  System.TypInfo,
  System.Variants,
  System.DateUtils,
  System.Generics.Collections,
  Bridge.Connection.Generator.Base,
  Bridge.Connection.Generator.Firebird,
  Bridge.Connection.Generator.MySQL,
  Bridge.Connection.Generator.Oracle,
  Bridge.Connection.Generator.Postgres,
  Bridge.Connection.Generator.SQLite,
  Bridge.Connection.Generator.SQLServer,
  Bridge.MetaData.Consts;

const
  EVIL = 'x''); DROP TABLE SQL_ITEM; --';
  PAGE_SIZE = 10;

// name=value of each parameter, in order.
function ParamText(const AParams: TParamValues): string;
var
  LParam: TParamValue;
begin
  Result := '';
  for LParam in AParams do
    Result := Result + LParam.Name + '=' + VarToStr(LParam.Value) + ';';
end;

// Assert.AreEqual ignores the case of strings by default.
procedure CheckText(const AExpected, AActual: string; const AMessage: string = '');
begin
  Assert.AreEqual(AExpected, AActual, False, AMessage);
end;

function CreateCriteria(const AItems: TArray<TCriterion>): TList<TCriterion>;
begin
  Result := TList<TCriterion>.Create;
  Result.AddRange(AItems);
end;

{ TSqlTestBase }

procedure TSqlTestBase.Setup;
begin
  // The connection is only used for the page limit.
  FScripts := TMetaDataScriptGenerator.Create(nil);
  FGenerator := TBaseSQLGenerator.Create;

  FItem := TSqlItem.Create;
  FItem.Id := 7;
  FItem.Name := 'Bolt';
  FItem.Quantity := 3;
  FItem.Price := 2;

  FStock := TSqlStock.Create;
  FStock.Id := 5000000000;
  FStock.IdCompany := 4;
  FStock.Balance := 9;
end;

procedure TSqlTestBase.TearDown;
begin
  FGenerator := nil;
  FStock.Free;
  FItem.Free;
  FScripts.Free;
end;

{ TSqlWriteTests }

procedure TSqlWriteTests.CheckCommand(const ACommand: TDBCommand; const ASQL, AParams: string);
begin
  CheckText(ASQL, ACommand.SQL);
  CheckText(AParams, ParamText(ACommand.Params));
end;

procedure TSqlWriteTests.Insert_AutoIncrement_LeavesTheKeyOut;
begin
  CheckCommand(FGenerator.GenerateInsert(FItem, FScripts),
    'INSERT INTO SQL_ITEM (NAME, QTY, PRICE) VALUES (:p0, :p1, :p2)',
    'p0=Bolt;p1=3;p2=2;');
end;

procedure TSqlWriteTests.Insert_CompositeKey_WritesBothKeys;
begin
  CheckCommand(FGenerator.GenerateInsert(FStock, FScripts),
    'INSERT INTO SQL_STOCK (STOCK_ID, COMPANY_ID, BALANCE) VALUES (:p0, :p1, :p2)',
    'p0=5000000000;p1=4;p2=9;');
end;

procedure TSqlWriteTests.Insert_ReturnsTheKey_InTheSyntaxOfTheDatabase;
const
  PARAMS = 'p0=Bolt;p1=3;p2=2;';
begin
  FGenerator := TPostgresGenerator.Create;
  CheckCommand(FGenerator.GenerateInsert(FItem, FScripts),
    'INSERT INTO SQL_ITEM (NAME, QTY, PRICE) VALUES (:p0, :p1, :p2) RETURNING ID', PARAMS);

  FGenerator := TFirebirdGenerator.Create;
  CheckCommand(FGenerator.GenerateInsert(FItem, FScripts),
    'INSERT INTO SQL_ITEM (NAME, QTY, PRICE) VALUES (:p0, :p1, :p2) RETURNING ID', PARAMS);

  FGenerator := TSQLServerGenerator.Create;
  CheckCommand(FGenerator.GenerateInsert(FItem, FScripts),
    'INSERT INTO [SQL_ITEM] (NAME, QTY, PRICE) OUTPUT INSERTED.ID VALUES (:p0, :p1, :p2);', PARAMS);

  // SQLite reads the key with a second command.
  FGenerator := TSQLiteGenerator.Create;
  CheckCommand(FGenerator.GenerateInsert(FItem, FScripts),
    'INSERT INTO SQL_ITEM (NAME, QTY, PRICE) VALUES (:p0, :p1, :p2)', PARAMS);
end;

procedure TSqlWriteTests.Insert_OwnKey_DoesNotReturnTheKey;
begin
  FGenerator := TPostgresGenerator.Create;
  Assert.IsFalse(FGenerator.GenerateInsert(FStock, FScripts).SQL.Contains('RETURNING'), 'Postgres');
  FGenerator := TFirebirdGenerator.Create;
  Assert.IsFalse(FGenerator.GenerateInsert(FStock, FScripts).SQL.Contains('RETURNING'), 'Firebird');
  FGenerator := TSQLServerGenerator.Create;
  Assert.IsFalse(FGenerator.GenerateInsert(FStock, FScripts).SQL.Contains('OUTPUT'), 'SQL Server');
end;

procedure TSqlWriteTests.Update_LeavesTheKeysOutOfSet;
begin
  CheckCommand(FGenerator.GenerateUpdate(FItem, FScripts),
    'UPDATE SQL_ITEM SET NAME = :p0, QTY = :p1, PRICE = :p2 WHERE ID = :pk0',
    'p0=Bolt;p1=3;p2=2;pk0=7;');
  CheckCommand(FGenerator.GenerateUpdate(FStock, FScripts),
    'UPDATE SQL_STOCK SET BALANCE = :p0 WHERE STOCK_ID = :pk0 AND COMPANY_ID = :pk1',
    'p0=9;pk0=5000000000;pk1=4;');
end;

procedure TSqlWriteTests.Delete_UsesOnlyTheKeys;
begin
  CheckCommand(FGenerator.GenerateDelete(FItem, FScripts),
    'DELETE FROM SQL_ITEM WHERE ID = :pk0', 'pk0=7;');
  CheckCommand(FGenerator.GenerateDelete(FStock, FScripts),
    'DELETE FROM SQL_STOCK WHERE STOCK_ID = :pk0 AND COMPANY_ID = :pk1',
    'pk0=5000000000;pk1=4;');
end;

procedure TSqlWriteTests.Patch_WritesOnlyTheGivenFields;
begin
  // The names come from the JSON, in camelCase, and keep their order.
  CheckCommand(FGenerator.GenerateUpdatePartial(FItem, FScripts, ['quantity', 'name']),
    'UPDATE SQL_ITEM SET QTY = :p0, NAME = :p1 WHERE ID = :pk0',
    'p0=3;p1=Bolt;pk0=7;');
end;

procedure TSqlWriteTests.Patch_CompositeKey_IsInWhere;
begin
  CheckCommand(FGenerator.GenerateUpdatePartial(FStock, FScripts, ['Balance']),
    'UPDATE SQL_STOCK SET BALANCE = :p0 WHERE STOCK_ID = :pk0 AND COMPANY_ID = :pk1',
    'p0=9;pk0=5000000000;pk1=4;');
end;

procedure TSqlWriteTests.CheckPatchRefused(const AFields: TArray<string>; const AMessage: string);
var
  LFields: TArray<string>;
begin
  LFields := AFields;
  Assert.WillRaiseWithMessage(
    procedure
    begin
      FGenerator.GenerateUpdatePartial(FStock, FScripts, LFields);
    end,
    Exception, AMessage);
end;

procedure TSqlWriteTests.Patch_RefusedFields_Raise;
begin
  CheckPatchRefused([], 'At least one field must be specified for partial update');
  CheckPatchRefused(['Balance', 'Color'], 'Field not found in entity: Color');
  // Only the property name is accepted.
  CheckPatchRefused(['Balance = 0, BALANCE'], 'Field not found in entity: Balance = 0, BALANCE');
  CheckPatchRefused(['Id'], 'Cannot update key field: Id');
  CheckPatchRefused(['IdCompany'], 'Cannot update key field: IdCompany');
end;

procedure TSqlWriteTests.Patch_SQLServer_QuotesTheTableLikeUpdate;
begin
  FGenerator := TSQLServerGenerator.Create;
  Assert.StartsWith('UPDATE [SQL_ITEM] SET ', FGenerator.GenerateUpdate(FItem, FScripts).SQL, False);
  Assert.StartsWith('UPDATE [SQL_ITEM] SET ',
    FGenerator.GenerateUpdatePartial(FItem, FScripts, ['Name']).SQL, False);
end;

procedure TSqlWriteTests.WithoutKey_UpdateDeleteAndPatch_Raise;
var
  LItem: TSqlNoKey;
begin
  // Without the key the command would reach every row.
  LItem := TSqlNoKey.Create;
  try
    LItem.Name := 'a';
    Assert.WillRaise(
      procedure
      begin
        FGenerator.GenerateUpdate(LItem, FScripts);
      end,
      EBridgeConnectionError, 'update');
    Assert.WillRaise(
      procedure
      begin
        FGenerator.GenerateDelete(LItem, FScripts);
      end,
      EBridgeConnectionError, 'delete');
    Assert.WillRaise(
      procedure
      begin
        FGenerator.GenerateUpdatePartial(LItem, FScripts, ['Name']);
      end,
      EBridgeConnectionError, 'patch');
  finally
    LItem.Free;
  end;
end;

procedure TSqlWriteTests.CompositeKeyWithoutId_UpdateDeleteAndPatch_Raise;
const
  MESSAGE_TEXT = 'Primary key not found for TSqlCompanyItem';
var
  LItem: TSqlCompanyItem;
  LGenerators: TArray<ISQLGenerator>;
  LGenerator: ISQLGenerator;
begin
  // With only the company in WHERE the command would reach all of its rows.
  LGenerators := [TBaseSQLGenerator.Create, TPostgresGenerator.Create, TFirebirdGenerator.Create,
    TSQLServerGenerator.Create, TSQLiteGenerator.Create, TMySQLGenerator.Create, TOracleGenerator.Create];
  LItem := TSqlCompanyItem.Create;
  try
    LItem.IdCompany := 4;
    LItem.Name := 'a';
    for LGenerator in LGenerators do
    begin
      FGenerator := LGenerator;
      Assert.WillRaiseWithMessage(
        procedure
        begin
          FGenerator.GenerateUpdate(LItem, FScripts);
        end,
        EBridgeConnectionError, MESSAGE_TEXT);
      Assert.WillRaiseWithMessage(
        procedure
        begin
          FGenerator.GenerateDelete(LItem, FScripts);
        end,
        EBridgeConnectionError, MESSAGE_TEXT);
      Assert.WillRaiseWithMessage(
        procedure
        begin
          FGenerator.GenerateUpdatePartial(LItem, FScripts, ['Name']);
        end,
        EBridgeConnectionError, MESSAGE_TEXT);
    end;

    // A custom generator may call the scripts directly.
    Assert.WillRaise(
      procedure
      begin
        FScripts.GenerateUpdateScript(LItem);
      end,
      EBridgeConnectionError, 'update script');
    Assert.WillRaise(
      procedure
      begin
        FScripts.GenerateDeleteScript(LItem);
      end,
      EBridgeConnectionError, 'delete script');
  finally
    LItem.Free;
  end;
end;

procedure TSqlWriteTests.CompositeKeyWithoutId_InsertAndRead_Work;
var
  LItem: TSqlCompanyItem;
  LCriteria: TList<TCriterion>;
begin
  LCriteria := CreateCriteria([TCriterion.Create('COMPANY_ID', coEqual, 4)]);
  LItem := TSqlCompanyItem.Create;
  try
    LItem.IdCompany := 4;
    LItem.Name := 'a';
    CheckCommand(FGenerator.GenerateInsert(LItem, FScripts),
      'INSERT INTO SQL_COMPANY_ITEM (COMPANY_ID, NAME) VALUES (:p0, :p1)', 'p0=4;p1=a;');
    CheckText('SELECT * FROM SQL_COMPANY_ITEM WHERE COMPANY_ID = :p0',
      FScripts.GenerateSelect(TSqlCompanyItem, LCriteria, nil, 0).SQL);
    Assert.StartsWith('SELECT * FROM SQL_COMPANY_ITEM WHERE COMPANY_ID = :f0 ORDER BY COMPANY_ID ASC',
      FScripts.GenerateCursorSelect(TSqlCompanyItem, nil, [], PAGE_SIZE, LCriteria).SQL, False);
  finally
    LItem.Free;
    LCriteria.Free;
  end;
end;

procedure TSqlWriteTests.NilObject_Raises;
begin
  Assert.WillRaise(
    procedure
    begin
      FGenerator.GenerateInsert(nil, FScripts);
    end,
    EBridgeConnectionError, 'insert');
  Assert.WillRaise(
    procedure
    begin
      FGenerator.GenerateUpdate(nil, FScripts);
    end,
    EBridgeConnectionError, 'update');
  Assert.WillRaise(
    procedure
    begin
      FGenerator.GenerateUpdatePartial(nil, FScripts, ['Name']);
    end,
    EBridgeConnectionError, 'patch');
  Assert.WillRaise(
    procedure
    begin
      FGenerator.GenerateDelete(nil, FScripts);
    end,
    EBridgeConnectionError, 'delete');
  Assert.WillRaise(
    procedure
    begin
      FScripts.GenerateInsertScript(nil);
    end,
    EBridgeMetaDataError, 'script');
end;

procedure TSqlWriteTests.Values_NeverGoIntoTheText;
var
  LCommand: TDBCommand;
begin
  FItem.Name := EVIL;

  LCommand := FGenerator.GenerateInsert(FItem, FScripts);
  Assert.IsFalse(LCommand.SQL.Contains('DROP'), LCommand.SQL);
  CheckText(EVIL, VarToStr(LCommand.Params[0].Value), 'insert');

  LCommand := FGenerator.GenerateUpdate(FItem, FScripts);
  Assert.IsFalse(LCommand.SQL.Contains('DROP'), LCommand.SQL);
  CheckText(EVIL, VarToStr(LCommand.Params[0].Value), 'update');

  LCommand := FGenerator.GenerateUpdatePartial(FItem, FScripts, ['Name']);
  Assert.IsFalse(LCommand.SQL.Contains('DROP'), LCommand.SQL);
  CheckText(EVIL, VarToStr(LCommand.Params[0].Value), 'patch');
end;

procedure TSqlWriteTests.CreateTable_DescribesTheColumns;
begin
  CheckText('CREATE TABLE SQL_ITEM (ID INTEGER PRIMARY KEY AUTOINCREMENT, NAME TEXT, ' +
    'QTY INTEGER, PRICE REAL)', FScripts.GenerateCreateTableScript(TSqlItem));
end;

{ TSqlSelectTests }

procedure TSqlSelectTests.CheckSelect(const ACriteria: TArray<TCriterion>; const AWhere, AParams: string);
var
  LCriteria: TList<TCriterion>;
  LResult: TCursorSelectResult;
begin
  LCriteria := CreateCriteria(ACriteria);
  try
    LResult := FScripts.GenerateSelect(TSqlItem, LCriteria, nil, 0);
    CheckText('SELECT * FROM SQL_ITEM WHERE ' + AWhere, LResult.SQL);
    CheckText(AParams, ParamText(LResult.ParamValues));
  finally
    LCriteria.Free;
  end;
end;

procedure TSqlSelectTests.Select_WithoutCriteria;
var
  LCriteria: TList<TCriterion>;
begin
  CheckText('SELECT * FROM SQL_ITEM', FScripts.GenerateSelect(TSqlItem, nil, nil, 0).SQL, 'nil');

  LCriteria := TList<TCriterion>.Create;
  try
    CheckText('SELECT * FROM SQL_ITEM', FScripts.GenerateSelect(TSqlItem, LCriteria, nil, 0).SQL, 'empty');
  finally
    LCriteria.Free;
  end;
end;

procedure TSqlSelectTests.Select_Operator_UsesAParameter(AOperator: TComparisonOperator; const ASQL: string);
begin
  CheckSelect([TCriterion.Create('QTY', AOperator, 5)], 'QTY ' + ASQL + ' :p0', 'p0=5;');
end;

procedure TSqlSelectTests.Select_Between_UsesTwoParameters;
begin
  CheckSelect([TCriterion.Create('QTY', coBetween, 1, 5), TCriterion.Create('NAME', coEqual, 'a')],
    'QTY BETWEEN :p0_1 AND :p0_2 AND NAME = :p1', 'p0_1=1;p0_2=5;p1=a;');
end;

procedure TSqlSelectTests.Select_NullChecks_HaveNoParameter;
begin
  CheckSelect([TCriterion.Create('NAME', coIsNull, Null), TCriterion.Create('QTY', coIsNotNull, Null, loOR)],
    'NAME IS NULL OR QTY IS NOT NULL', '');
end;

procedure TSqlSelectTests.Select_Group_KeepsTheParentheses;
begin
  CheckSelect([
    TCriterion.Create('QTY', coGreater, 1),
    TCriterion.Create(ctOpenGroup),
    TCriterion.Create('NAME', coEqual, 'a'),
    TCriterion.Create('NAME', coEqual, 'b', loOR),
    TCriterion.Create(ctCloseGroup),
    TCriterion.Create('PRICE', coLess, 9)],
    'QTY > :p0 AND (NAME = :p1 OR NAME = :p2) AND PRICE < :p3', 'p0=1;p1=a;p2=b;p3=9;');
end;

procedure TSqlSelectTests.Select_OrderBy_UsesTheColumn;
begin
  CheckText('SELECT * FROM SQL_ITEM ORDER BY QTY DESC, NAME ASC',
    FScripts.GenerateSelect(TSqlItem, nil,
      [TOrderByItem.Create('quantity', True), TOrderByItem.Create('Name')], 0).SQL);
end;

procedure TSqlSelectTests.Select_Value_NeverGoesIntoTheText;
begin
  CheckSelect([TCriterion.Create('NAME', coEqual, EVIL)], 'NAME = :p0', 'p0=' + EVIL + ';');
end;

procedure TSqlSelectTests.Select_NilClass_Raises;
begin
  Assert.WillRaise(
    procedure
    begin
      FScripts.GenerateSelect(nil, nil, nil, 0);
    end,
    EBridgeMetaDataError);
end;

procedure TSqlSelectTests.In_Array_UsesOneParameterPerValue;
begin
  CheckSelect([TCriterion.Create('QTY', coIN, VarArrayOf([1, 2, 3]))],
    'QTY IN (:p0_1, :p0_2, :p0_3)', 'p0_1=1;p0_2=2;p0_3=3;');
  // In an array the text is the value: nothing is split or unquoted.
  CheckSelect([TCriterion.Create('NAME', 'in', VarArrayOf(['a, b', '''c''', ' d ', '']))],
    'NAME IN (:p0_1, :p0_2, :p0_3, :p0_4)', 'p0_1=a, b;p0_2=''c'';p0_3= d ;p0_4=;');
end;

procedure TSqlSelectTests.In_Text_IsSplitAtTheCommas;
begin
  CheckSelect([TCriterion.Create('QTY', coIN, '1, -2 ,3')],
    'QTY IN (:p0_1, :p0_2, :p0_3)', 'p0_1=1;p0_2=-2;p0_3=3;');
  CheckSelect([TCriterion.Create('NAME', coIN, 'red, dark blue ,O''Brien')],
    'NAME IN (:p0_1, :p0_2, :p0_3)', 'p0_1=red;p0_2=dark blue;p0_3=O''Brien;');
  // A blank item is not a value.
  CheckSelect([TCriterion.Create('QTY', coIN, ' ,1,, 2,')],
    'QTY IN (:p0_1, :p0_2)', 'p0_1=1;p0_2=2;');
end;

procedure TSqlSelectTests.In_QuotedText_KeepsCommasAndSpaces;
begin
  CheckSelect([TCriterion.Create('NAME', coIN, '''a, b'' , ''O''''Brien'','' c '','''',d')],
    'NAME IN (:p0_1, :p0_2, :p0_3, :p0_4, :p0_5)', 'p0_1=a, b;p0_2=O''Brien;p0_3= c ;p0_4=;p0_5=d;');
end;

procedure TSqlSelectTests.In_SingleValue_UsesOneParameter;
begin
  CheckSelect([TCriterion.Create('QTY', coIN, 5)], 'QTY IN (:p0_1)', 'p0_1=5;');
  CheckSelect([TCriterion.Create('QTY', coIN, '5')], 'QTY IN (:p0_1)', 'p0_1=5;');
  CheckSelect([TCriterion.Create('NAME', coIN, 'Bolt')], 'NAME IN (:p0_1)', 'p0_1=Bolt;');
end;

procedure TSqlSelectTests.In_WithoutValues_FindsNothing;
begin
  CheckSelect([TCriterion.Create('QTY', coIN, '')], '1 = 0', '');
  CheckSelect([TCriterion.Create('QTY', coIN, ' , ')], '1 = 0', '');
  CheckSelect([TCriterion.Create('QTY', coIN, Null)], '1 = 0', '');
  CheckSelect([TCriterion.Create('QTY', coIN, Unassigned)], '1 = 0', '');
  CheckSelect([TCriterion.Create('QTY', coIN, VarArrayOf([]))], '1 = 0', '');
  // NULL is never equal to anything, so it does not count as a value.
  CheckSelect([TCriterion.Create('QTY', coIN, VarArrayOf([Null]))], '1 = 0', '');
  CheckSelect([TCriterion.Create('QTY', coIN, VarArrayOf([Null, 2]))], 'QTY IN (:p0_1)', 'p0_1=2;');
  // The other conditions stay in place.
  CheckSelect([TCriterion.Create('NAME', coEqual, 'a'), TCriterion.Create('QTY', coIN, '')],
    'NAME = :p0 AND 1 = 0', 'p0=a;');
end;

procedure TSqlSelectTests.CheckInRefused(const AColumn: string; const AValue: Variant);
var
  LCriteria: TList<TCriterion>;
begin
  LCriteria := CreateCriteria([TCriterion.Create(AColumn, coIN, AValue)]);
  try
    Assert.WillRaise(
      procedure
      begin
        FScripts.GenerateSelect(TSqlEvent, LCriteria, nil, 0);
      end,
      EBridgeConnectionError, AColumn);
  finally
    LCriteria.Free;
  end;
end;

procedure TSqlSelectTests.In_InvalidText_Raises;
begin
  CheckInRefused('OTHER', '''not closed');
  CheckInRefused('OTHER', '''a'' b');
  CheckInRefused('ID', 'abc');
  CheckInRefused('ID', '1.5');
  CheckInRefused('ID', '1) OR (1 = 1');
  CheckInRefused('ID', 'SELECT ID FROM SQL_ITEM');
  CheckInRefused('ACTIVE', 'maybe');
  CheckInRefused('TOTAL', '1,5a');
  CheckInRefused('HAPPENED_AT', '31/12/2026');
  CheckInRefused('ID', VarArrayOf([1, VarArrayOf([2])]));
end;

procedure TSqlSelectTests.In_Value_NeverGoesIntoTheText;
begin
  CheckSelect([TCriterion.Create('NAME', coIN, EVIL)], 'NAME IN (:p0_1)', 'p0_1=' + EVIL + ';');
  CheckSelect([TCriterion.Create('NAME', coIN, VarArrayOf([EVIL]))], 'NAME IN (:p0_1)', 'p0_1=' + EVIL + ';');
end;

procedure TSqlSelectTests.In_Group_HasNoRepeatedParameter;
begin
  CheckSelect([
    TCriterion.Create('PRICE', coBetween, 1, 9),
    TCriterion.Create(ctOpenGroup),
    TCriterion.Create('QTY', coIN, '1,2'),
    TCriterion.Create('NAME', coIN, 'a,b', loOR),
    TCriterion.Create('QTY', coEqual, 7, loOR),
    TCriterion.Create(ctCloseGroup),
    TCriterion.Create('QTY', coIN, VarArrayOf([3]))],
    'PRICE BETWEEN :p0_1 AND :p0_2 AND (QTY IN (:p1_1, :p1_2) OR NAME IN (:p2_1, :p2_2) OR QTY = :p3) ' +
    'AND QTY IN (:p4_1)',
    'p0_1=1;p0_2=9;p1_1=1;p1_2=2;p2_1=a;p2_2=b;p3=7;p4_1=3;');
end;

function TSqlSelectTests.InParams(AClass: TClass; const AColumn: string; const AValue: Variant): TParamValues;
var
  LCriteria: TList<TCriterion>;
begin
  LCriteria := CreateCriteria([TCriterion.Create(AColumn, coIN, AValue)]);
  try
    Result := FScripts.GenerateSelect(AClass, LCriteria, nil, 0).ParamValues;
  finally
    LCriteria.Free;
  end;
end;

procedure TSqlSelectTests.CheckInTypes(AClass: TClass; const AColumn: string; const AValue: Variant;
  const ATypes: TArray<TVarType>);
var
  LParams: TParamValues;
  I: Integer;
begin
  LParams := InParams(AClass, AColumn, AValue);
  Assert.AreEqual(Integer(Length(ATypes)), Integer(Length(LParams)), AColumn);
  for I := 0 to High(ATypes) do
    Assert.AreEqual(Integer(ATypes[I]), Integer(VarType(LParams[I].Value)), AColumn + ' ' + IntToStr(I));
end;

procedure TSqlSelectTests.In_Parameters_FollowTheTypeOfTheColumn;
var
  LParams: TParamValues;
  LNumber: Integer;
begin
  LNumber := 2; // a literal in VarArrayOf would be a Byte
  // A database such as PostgreSQL refuses to compare an integer with a text.
  CheckInTypes(TSqlItem, 'QTY', '1,''2''', [varInteger, varInteger]);
  CheckInTypes(TSqlItem, 'qty', VarArrayOf(['1', LNumber]), [varInteger, varInteger]);
  CheckInTypes(TSqlEvent, 'ID', '1,5000000000', [varInteger, varInt64]);
  CheckInTypes(TSqlItem, 'PRICE', '1.5,2', [varDouble, varDouble]);
  CheckInTypes(TSqlEvent, 'TOTAL', '1.5', [varCurrency]);
  CheckInTypes(TSqlEvent, 'ACTIVE', 'true,0', [varBoolean, varBoolean]);
  CheckInTypes(TSqlItem, 'NAME', '1,2', [varUString, varUString]);
  CheckInTypes(TSqlItem, 'NAME', VarArrayOf([1]), [varUString]);
  CheckInTypes(TSqlEvent, 'STARTS_AT', '''10:30:00''', [varDate]);

  LParams := InParams(TSqlEvent, 'HAPPENED_AT', '''2026-12-31'',2026-12-31 23:59:58,2026-12-31T23:59:58');
  Assert.AreEqual(3, Integer(Length(LParams)));
  Assert.AreEqual(Integer(varDate), Integer(VarType(LParams[0].Value)));
  Assert.IsTrue(SameDateTime(EncodeDate(2026, 12, 31), VarToDateTime(LParams[0].Value)), 'date');
  Assert.IsTrue(SameDateTime(EncodeDateTime(2026, 12, 31, 23, 59, 58, 0),
    VarToDateTime(LParams[1].Value)), 'space');
  Assert.IsTrue(SameDateTime(EncodeDateTime(2026, 12, 31, 23, 59, 58, 0),
    VarToDateTime(LParams[2].Value)), 'T');
end;

procedure TSqlSelectTests.In_UnknownColumn_FollowsTheQuotes;
var
  LNumber: Integer;
begin
  LNumber := 2; // a literal in VarArrayOf would be a Byte
  // Without the type of the column the text means what it meant in the SQL.
  CheckInTypes(TSqlItem, 'X.CODE', '1,''2'',3.5,ab,$F', [varInteger, varUString, varDouble, varUString, varUString]);
  CheckInTypes(TSqlItem, 'X.CODE', VarArrayOf(['1', LNumber]), [varUString, varInteger]);
end;

procedure TSqlSelectTests.In_Cursor_UsesOneParameterPerValue;
begin
  CheckCursor(CursorSelect(TSqlItem, FItem, [],
    [TCriterion.Create('QTY', coIN, '1,2'), TCriterion.Create('NAME', 'in', VarArrayOf([EVIL]), loOR)]),
    'SELECT * FROM SQL_ITEM WHERE (QTY IN (:f0_1, :f0_2) OR NAME IN (:f1_1)) AND ((ID > :c2)) ORDER BY ID ASC',
    'f0_1=1;f0_2=2;f1_1=' + EVIL + ';c2=7;');
  CheckCursor(CursorSelect(TSqlItem, nil, [], [TCriterion.Create('QTY', coIN, '')]),
    'SELECT * FROM SQL_ITEM WHERE 1 = 0 ORDER BY ID ASC', '');
end;

function TSqlSelectTests.CursorSelect(AClass: TClass; ALastItem: TObject;
  const AOrderBy: TArray<TOrderByItem>; const ACriteria: TArray<TCriterion>): TCursorSelectResult;
var
  LCriteria: TList<TCriterion>;
begin
  LCriteria := CreateCriteria(ACriteria);
  try
    Result := FScripts.GenerateCursorSelect(AClass, ALastItem, AOrderBy, PAGE_SIZE, LCriteria);
  finally
    LCriteria.Free;
  end;
end;

procedure TSqlSelectTests.CheckCursor(const AResult: TCursorSelectResult; const ASQL, AParams: string);
var
  LSQL: string;
begin
  LSQL := AResult.SQL.Replace(' LIMIT ' + IntToStr(PAGE_SIZE), '');
  // The logic operators come with two spaces on each side.
  CheckText(ASQL, LSQL.Replace('  ', ' ', [rfReplaceAll]));
  CheckText(AParams, ParamText(AResult.ParamValues));
end;

procedure TSqlSelectTests.Cursor_FirstPage_HasNoWhere;
begin
  CheckCursor(CursorSelect(TSqlItem, nil, [TOrderByItem.Create('Quantity', True)], []),
    'SELECT * FROM SQL_ITEM ORDER BY QTY DESC, ID ASC', '');
  // The key alone gives a unique order.
  CheckCursor(CursorSelect(TSqlItem, nil, [], []),
    'SELECT * FROM SQL_ITEM ORDER BY ID ASC', '');
end;

procedure TSqlSelectTests.Cursor_NextPage_ComparesOrderAndKey;
begin
  CheckCursor(CursorSelect(TSqlItem, FItem, [TOrderByItem.Create('Quantity', True)], []),
    'SELECT * FROM SQL_ITEM WHERE (QTY < :c0) OR (QTY = :c1 AND ID > :c2) ORDER BY QTY DESC, ID ASC',
    'c0=3;c1=3;c2=7;');
  // The key is not repeated when it is already in the order.
  CheckCursor(CursorSelect(TSqlItem, FItem, [TOrderByItem.Create('id', True)], []),
    'SELECT * FROM SQL_ITEM WHERE (ID < :c0) ORDER BY ID DESC', 'c0=7;');
end;

procedure TSqlSelectTests.Cursor_CompositeKey_ComesBeforeTheKey;
begin
  CheckCursor(CursorSelect(TSqlStock, FStock, [], []),
    'SELECT * FROM SQL_STOCK WHERE (COMPANY_ID > :c0) OR (COMPANY_ID = :c1 AND STOCK_ID > :c2) ' +
    'ORDER BY COMPANY_ID ASC, STOCK_ID ASC',
    'c0=4;c1=4;c2=5000000000;');
end;

procedure TSqlSelectTests.Cursor_Parameters_KeepTheTypeOfTheirColumn;
var
  LResult: TCursorSelectResult;
begin
  LResult := CursorSelect(TSqlItem, FItem, [TOrderByItem.Create('Name')], []);
  Assert.AreEqual(3, Integer(Length(LResult.ParamValues)));
  Assert.IsTrue(LResult.ParamValues[0].TypeKind = tkUString, 'c0 is NAME');
  Assert.IsTrue(LResult.ParamValues[1].TypeKind = tkUString, 'c1 is NAME');
  Assert.IsTrue(LResult.ParamValues[2].TypeKind = tkInteger, 'c2 is ID');
end;

procedure TSqlSelectTests.Cursor_FiltersWithOr_StayTogether;
begin
  // AND binds before OR: without the parentheses the rows of the first filter
  // would ignore the cursor and come back on every page.
  CheckCursor(CursorSelect(TSqlItem, FItem, [],
    [TCriterion.Create('QTY', coEqual, 1), TCriterion.Create('NAME', coEqual, 'a', loOR)]),
    'SELECT * FROM SQL_ITEM WHERE (QTY = :f0 OR NAME = :f1) AND ((ID > :c2)) ORDER BY ID ASC',
    'f0=1;f1=a;c2=7;');
end;

procedure TSqlSelectTests.Cursor_Value_NeverGoesIntoTheText;
var
  LResult: TCursorSelectResult;
begin
  FItem.Name := EVIL;
  LResult := CursorSelect(TSqlItem, FItem, [TOrderByItem.Create('Name')],
    [TCriterion.Create('NAME', coLike, EVIL)]);
  Assert.IsFalse(LResult.SQL.Contains('DROP'), LResult.SQL);
  Assert.AreEqual(4, Integer(Length(LResult.ParamValues)));
end;

procedure TSqlSelectTests.Cursor_UnknownOrder_Raises;
begin
  Assert.WillRaise(
    procedure
    begin
      CursorSelect(TSqlItem, FItem, [TOrderByItem.Create('Color')], []);
    end,
    EBridgeMetaDataError);
end;

procedure TSqlSelectTests.Cursor_NilClass_Raises;
begin
  Assert.WillRaise(
    procedure
    begin
      CursorSelect(nil, nil, [], []);
    end,
    EBridgeMetaDataError);
end;

initialization
  TDUnitX.RegisterTestFixture(TSqlWriteTests);
  TDUnitX.RegisterTestFixture(TSqlSelectTests);

end.
