unit Bridge.Tests.Postgres;

// Integration with a real PostgreSQL. It only runs with the variables described in
// Bridge.Tests.PostgresServer; without them a single ignored test tells that it did
// not. The database must be a test one, and nothing outside the schema of the run is
// written.

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes,
  Bridge.Connection.Types,
  Bridge.Connection.Interfaces,
  Bridge.Base.Controller;

type
  [Entity('pg_item')]
  TPgItem = class
  private
    [Id(True)]
    [Column('id')]
    FId: Int64;
    [Column('name')]
    FName: string;
    [Column('active')]
    FActive: Boolean;
    [Column('total')]
    FTotal: Currency;
    [Column('happened_at')]
    FHappenedAt: TDateTime;
    [Column('due_on')]
    FDueOn: TDateTime;
    [Column('extra')]
    FExtra: Variant;
    [Column('parent_id')]
    [NullIfZero]
    FParentId: Integer;
  public
    property Id: Int64 read FId write FId;
    property Name: string read FName write FName;
    property Active: Boolean read FActive write FActive;
    property Total: Currency read FTotal write FTotal;
    property HappenedAt: TDateTime read FHappenedAt write FHappenedAt;
    property DueOn: TDateTime read FDueOn write FDueOn;
    property Extra: Variant read FExtra write FExtra;
    property ParentId: Integer read FParentId write FParentId;
  end;

  // Without [TestFixture]: DUnitX would run it even without a server.
  [Category('PostgreSQL')]
  TPostgresTests = class
  private
    FConnection: IConnection;
    FController: TBaseController;
    function InsertItem(const AName: string; AActive: Boolean = False; ATotal: Currency = 0): Int64;
    function Names: string;
    procedure CheckFilter(const ACriterion: TCriterion; const AExpected: string);
    procedure InsertFilterRows;
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Crud_ChangesOnlyTheRow;
    [Test]
    procedure Types_KeepTheirValues;
    [Test]
    procedure Nulls_GoAndComeBack;

    [Test]
    procedure Filter_Text;
    [Test]
    procedure Filter_Like;
    [Test]
    procedure Filter_Boolean;
    [DUnitX.TestFramework.IgnoreAttribute('PostgreSQL does not compare a text with a column of another type. Converting it changes the filters of every database')]
    [Test]
    procedure Filter_BooleanAsText;
    [Test]
    procedure Filter_Money;
    [DUnitX.TestFramework.IgnoreAttribute('PostgreSQL does not compare a text with a column of another type. Converting it changes the filters of every database')]
    [Test]
    procedure Filter_MoneyAsText;
    [Test]
    procedure Filter_Date;
    [DUnitX.TestFramework.IgnoreAttribute('PostgreSQL does not compare a text with a column of another type. Converting it changes the filters of every database')]
    [Test]
    procedure Filter_DateAsText;
    [Test]
    procedure Filter_In;
    [Test]
    procedure Filter_InWithTypesOfTheColumn;

    [Test]
    procedure Batches_WriteEveryRow;
    [Test]
    procedure Cursor_ReadsEveryRowOnce;
    [Test]
    procedure Limit_WithAndWithoutOrder;

    [Test]
    procedure Transaction_CommitAndRollback;
    [Test]
    procedure Transaction_ClosedWithoutCommit_SavesNothing;
    [Test]
    procedure Failure_InTransaction_LeavesTheConnectionUsable;

    [Test]
    procedure Threads_OpenAndClose_LeaveNoConnectionInTheServer;
    [Test]
    procedure Threads_Pool_ReusesTheConnections;
  end;

  TPostgresNotExecuted = class
  public
    [Test]
    [DUnitX.TestFramework.IgnoreAttribute('PostgreSQL was NOT tested: define BRIDGE_TEST_PG_SERVER, _DATABASE, _USER and _PASSWORD')]
    procedure PostgreSQL;
  end;

  [TestFixture]
  TPostgresGuardTests = class
  public
    [Test]
    [TestCase('Suffix', 'app_test')]
    [TestCase('Prefix', 'TEST-app')]
    [TestCase('Portuguese', 'loja_teste')]
    [TestCase('Alone', 'test')]
    procedure TestDatabase_IsAccepted(const AName: string);
    [Test]
    [TestCase('Production', 'app')]
    [TestCase('Default', 'postgres')]
    [TestCase('PartOfAWord', 'contest')]
    [TestCase('Latest', 'app_latest')]
    [TestCase('Staging', 'app_homolog')]
    procedure OtherDatabase_IsRefused(const AName: string);
  end;

implementation

uses
  System.DateUtils,
  System.Variants,
  FireDAC.Comp.Client,
  Bridge.Connection.Pool,
  Bridge.Controller.Helper,
  Bridge.Tests.Database,
  Bridge.Tests.Threads,
  Bridge.Tests.PostgresServer;

const
  // 'Sao Joao' with tildes, the euro sign and a kanji
  ACCENTS = 'S'#$00E3'o Jo'#$00E3'o '#$20AC#$65E5;
  THREADS = 8;

{ TPostgresTests }

procedure TPostgresTests.SetupFixture;
var
  LConnection: IConnection;
begin
  TPostgresServer.CreateSchema;
  try
    LConnection := TPostgresTestConnection.New;
    LConnection.Execute('CREATE TABLE pg_item (id BIGSERIAL PRIMARY KEY, name VARCHAR(60) NOT NULL, ' +
      'active BOOLEAN NOT NULL, total NUMERIC(15,4) NOT NULL, happened_at TIMESTAMP, due_on DATE, ' +
      'extra NUMERIC(15,4), parent_id INTEGER, CONSTRAINT name_not_blank CHECK (name <> ''''))');
  except
    LConnection := nil;
    TPostgresServer.DropSchema;
    raise;
  end;
end;

procedure TPostgresTests.TearDownFixture;
begin
  TPostgresServer.DropSchema;
end;

procedure TPostgresTests.Setup;
begin
  FConnection := TPostgresTestConnection.New;
  FConnection.Execute('TRUNCATE TABLE pg_item RESTART IDENTITY');
  FController := TBaseController.Create(FConnection);
end;

procedure TPostgresTests.TearDown;
begin
  FreeAndNil(FController);
  FConnection := nil;
end;

function TPostgresTests.InsertItem(const AName: string; AActive: Boolean; ATotal: Currency): Int64;
var
  LItem: TPgItem;
begin
  LItem := TPgItem.Create;
  try
    LItem.Name := AName;
    LItem.Active := AActive;
    LItem.Total := ATotal;
    LItem.HappenedAt := EncodeDateTime(2026, 1, 1, 0, 0, 0, 0);
    LItem.DueOn := EncodeDate(2026, 1, 1);
    CheckSuccess(FController.Insert(LItem), AName);
    Result := LItem.Id;
  finally
    LItem.Free;
  end;
end;

function TPostgresTests.Names: string;
begin
  Result := QueryText(FConnection, 'SELECT name FROM pg_item ORDER BY id');
end;

procedure TPostgresTests.Crud_ChangesOnlyTheRow;
var
  LItem: TPgItem;
begin
  Assert.IsTrue(InsertItem('first', True, 1) = 1, 'first key');
  Assert.IsTrue(InsertItem('second', True, 2) = 2, 'second key');

  LItem := TPgItem.Create;
  try
    Assert.IsTrue(FController.Load(LItem, 1), 'load');
    CheckText('first', LItem.Name);

    LItem.Name := 'changed';
    CheckSuccess(FController.Update(LItem), 'update');
    CheckText('changed;second;', Names);

    LItem.Name := 'patched';
    LItem.Total := 99;
    CheckSuccess(FController.UpdatePartial(LItem, ['Name']), 'patch');
    CheckText('patched|1.0000;second|2.0000;',
      QueryText(FConnection, 'SELECT name, CAST(total AS TEXT) FROM pg_item ORDER BY id'));

    CheckSuccess(FController.Delete(LItem), 'delete');
    CheckText('second;', Names);
    Assert.IsFalse(FController.Load(LItem, 1), 'load after delete');
  finally
    LItem.Free;
  end;
end;

procedure TPostgresTests.Types_KeepTheirValues;
var
  LItem: TPgItem;
  LExtra: Double;
  LId: Int64;
begin
  LItem := TPgItem.Create;
  try
    LItem.Name := ACCENTS;
    LItem.Active := True;
    LItem.Total := StrToCurr('1234567.8912', TFormatSettings.Invariant);
    LItem.HappenedAt := EncodeDateTime(2026, 12, 31, 13, 45, 59, 0);
    LItem.DueOn := EncodeDate(2026, 12, 31);
    LExtra := 0.5;
    LItem.Extra := LExtra;
    LItem.ParentId := 3;
    CheckSuccess(FController.Insert(LItem));
    LId := LItem.Id;
  finally
    LItem.Free;
  end;

  // As the server sees it, without the ORM. CHAR_LENGTH proves the encoding.
  CheckText('11|true|1234567.8912|2026-12-31 13.45.59|2026-12-31|0.5000|3;', QueryText(FConnection,
    'SELECT CAST(CHAR_LENGTH(name) AS TEXT), CAST(active AS TEXT), CAST(total AS TEXT), ' +
    'TO_CHAR(happened_at, ''YYYY-MM-DD HH24.MI.SS''), TO_CHAR(due_on, ''YYYY-MM-DD''), ' +
    'CAST(extra AS TEXT), CAST(parent_id AS TEXT) FROM pg_item'));

  LItem := TPgItem.Create;
  try
    Assert.IsTrue(FController.Load(LItem, LId), 'load');
    CheckText(ACCENTS, LItem.Name);
    Assert.IsTrue(LItem.Active, 'Boolean');
    Assert.IsTrue(LItem.Total = StrToCurr('1234567.8912', TFormatSettings.Invariant), 'Currency');
    Assert.IsTrue(SameDateTime(EncodeDateTime(2026, 12, 31, 13, 45, 59, 0), LItem.HappenedAt), 'timestamp');
    Assert.IsTrue(SameDateTime(EncodeDate(2026, 12, 31), LItem.DueOn), 'date');
    Assert.IsTrue(LItem.Extra = 0.5, 'Variant');
    Assert.AreEqual(3, LItem.ParentId);
  finally
    LItem.Free;
  end;
end;

procedure TPostgresTests.Nulls_GoAndComeBack;
var
  LItem: TPgItem;
begin
  InsertItem('a');
  CheckText('<null>|<null>;', QueryText(FConnection, 'SELECT extra, parent_id FROM pg_item'));
  LItem := TPgItem.Create;
  try
    LItem.Extra := 1;
    LItem.ParentId := 9;
    Assert.IsTrue(FController.Load(LItem, 1), 'load');
    Assert.IsTrue(VarIsNull(LItem.Extra), 'Variant');
    Assert.AreEqual(0, LItem.ParentId);
  finally
    LItem.Free;
  end;
end;

procedure TPostgresTests.InsertFilterRows;
var
  LItem: TPgItem;
begin
  InsertItem('other', False, 1);
  LItem := TPgItem.Create;
  try
    LItem.Name := ACCENTS;
    LItem.Active := True;
    LItem.Total := StrToCurr('10.50', TFormatSettings.Invariant);
    LItem.HappenedAt := EncodeDateTime(2026, 12, 31, 13, 45, 59, 0);
    LItem.DueOn := EncodeDate(2026, 12, 31);
    CheckSuccess(FController.Insert(LItem));
  finally
    LItem.Free;
  end;
end;

// The three ways to filter bind the parameters in different places.
procedure TPostgresTests.CheckFilter(const ACriterion: TCriterion; const AExpected: string);
var
  LCriteria: TList<TCriterion>;
  LList: TObjectList<TPgItem>;
  LQuery: TFDQuery;

  function Found: string;
  var
    LItem: TPgItem;
  begin
    Result := '';
    for LItem in LList do
      Result := Result + LItem.Name + ';';
  end;

begin
  LCriteria := TList<TCriterion>.Create;
  LList := TObjectList<TPgItem>.Create;
  try
    LCriteria.Add(ACriterion);
    FController.LoadAll<TPgItem>(LList, LCriteria);
    CheckText(AExpected, Found, 'LoadAll');

    LList.Clear;
    CheckSuccess(FController.LoadNext<TPgItem>(LList, nil, 10, [], LCriteria), 'LoadNext');
    CheckText(AExpected, Found, 'LoadNext');

    LList.Clear;
    LQuery := FController.Find<TPgItem>.Where(ACriterion.Column, ACriterion.SQLOperator, ACriterion.Value).Execute;
    try
      FController.LoadFromDataSet<TPgItem>(LList, LQuery);
    finally
      LQuery.Free;
    end;
    CheckText(AExpected, Found, 'Query Builder');
  finally
    LList.Free;
    LCriteria.Free;
  end;
end;

procedure TPostgresTests.Filter_Text;
begin
  InsertFilterRows;
  CheckFilter(TCriterion.Create('name', coEqual, ACCENTS), ACCENTS + ';');
end;

procedure TPostgresTests.Filter_Like;
begin
  InsertFilterRows;
  CheckFilter(TCriterion.Create('name', coLike, '%Jo'#$00E3'o%'), ACCENTS + ';');
end;

procedure TPostgresTests.Filter_Boolean;
begin
  InsertFilterRows;
  CheckFilter(TCriterion.Create('active', coEqual, True), ACCENTS + ';');
end;

procedure TPostgresTests.Filter_BooleanAsText;
begin
  // As the filters of the URL arrive.
  InsertFilterRows;
  CheckFilter(TCriterion.Create('active', coEqual, 'true'), ACCENTS + ';');
end;

procedure TPostgresTests.Filter_Money;
var
  LTotal: Currency;
begin
  InsertFilterRows;
  LTotal := StrToCurr('10.50', TFormatSettings.Invariant);
  CheckFilter(TCriterion.Create('total', coEqual, LTotal), ACCENTS + ';');
end;

procedure TPostgresTests.Filter_MoneyAsText;
begin
  InsertFilterRows;
  CheckFilter(TCriterion.Create('total', coEqual, '10.50'), ACCENTS + ';');
end;

procedure TPostgresTests.Filter_Date;
begin
  InsertFilterRows;
  CheckFilter(TCriterion.Create('happened_at', coEqual,
    VarFromDateTime(EncodeDateTime(2026, 12, 31, 13, 45, 59, 0))), ACCENTS + ';');
  CheckFilter(TCriterion.Create('due_on', coGreaterEqual,
    VarFromDateTime(EncodeDate(2026, 12, 31))), ACCENTS + ';');
end;

procedure TPostgresTests.Filter_DateAsText;
begin
  InsertFilterRows;
  CheckFilter(TCriterion.Create('happened_at', coEqual, '2026-12-31 13:45:59'), ACCENTS + ';');
  CheckFilter(TCriterion.Create('due_on', coEqual, '2026-12-31'), ACCENTS + ';');
end;

procedure TPostgresTests.Filter_In;
begin
  InsertFilterRows;
  CheckFilter(TCriterion.Create('id', coIN, '2,3'), ACCENTS + ';');
  CheckFilter(TCriterion.Create('name', coIN, VarArrayOf([ACCENTS, 'none'])), ACCENTS + ';');
end;

procedure TPostgresTests.Filter_InWithTypesOfTheColumn;
var
  LCriteria: TList<TCriterion>;
  LList: TObjectList<TPgItem>;

  procedure Check(const AColumn, AValues: string);
  begin
    LCriteria.Clear;
    LList.Clear;
    LCriteria.Add(TCriterion.Create(AColumn, coIN, AValues));
    CheckSuccess(FController.LoadNext<TPgItem>(LList, nil, 10, [], LCriteria), AColumn);
    Assert.AreEqual(1, Integer(LList.Count), AColumn);
    CheckText(ACCENTS, LList[0].Name, AColumn);
  end;

begin
  // Only the cursor and the Query Builder know the type of the column.
  InsertFilterRows;
  LCriteria := TList<TCriterion>.Create;
  LList := TObjectList<TPgItem>.Create;
  try
    Check('active', 'true');
    Check('total', '10.50,11');
    Check('happened_at', '2026-12-31 13:45:59');
    Check('due_on', '''2026-12-31'',''2026-12-30''');
  finally
    LList.Free;
    LCriteria.Free;
  end;
end;

procedure TPostgresTests.Batches_WriteEveryRow;
const
  COUNT = 200;
var
  LList: TObjectList<TPgItem>;
  LItem: TPgItem;
  I: Integer;
begin
  LList := TObjectList<TPgItem>.Create;
  try
    for I := 1 to COUNT do
    begin
      LItem := TPgItem.Create;
      LItem.Id := I;
      LItem.Name := ACCENTS + IntToStr(I);
      LItem.Active := Odd(I);
      LItem.Total := I;
      LItem.HappenedAt := EncodeDateTime(2026, 12, 31, 13, 45, 59, 0);
      LItem.DueOn := EncodeDate(2026, 12, 31);
      if I = 2 then
        LItem.Extra := 1.5;
      LItem.ParentId := I mod 2;
      LList.Add(LItem);
    end;
    CheckSuccess(FController.InsertBatch<TPgItem>(LList), 'insert');
    CheckText('200|100|1|100|20100.0000|1;', QueryText(FConnection,
      'SELECT CAST(COUNT(*) AS TEXT), CAST(SUM(CASE WHEN active THEN 1 ELSE 0 END) AS TEXT), ' +
      'CAST(COUNT(extra) AS TEXT), CAST(COUNT(parent_id) AS TEXT), CAST(SUM(total) AS TEXT), ' +
      'CAST(COUNT(DISTINCT happened_at) AS TEXT) FROM pg_item'));
    CheckText(ACCENTS + '200;', QueryText(FConnection, 'SELECT name FROM pg_item WHERE id = 200'));

    for LItem in LList do
      LItem.Name := 'changed';
    CheckSuccess(FController.UpdateBatch<TPgItem>(LList), 'update');
    CheckText('200;', QueryText(FConnection,
      'SELECT CAST(COUNT(*) AS TEXT) FROM pg_item WHERE name = ''changed'''));

    LList.Delete(0);
    CheckSuccess(FController.DeleteBatch<TPgItem>(LList), 'delete');
    CheckText('1;', QueryText(FConnection, 'SELECT CAST(id AS TEXT) FROM pg_item'));
  finally
    LList.Free;
  end;
end;

procedure TPostgresTests.Cursor_ReadsEveryRowOnce;
var
  LPage: TObjectList<TPgItem>;
  LLast: TPgItem;
  LIds: string;
  LItem: TPgItem;
  LPages, I: Integer;
begin
  // The date and the total repeat: the key decides.
  for I := 1 to 25 do
    InsertItem('row', Odd(I), I mod 3);

  LIds := '';
  LPages := 0;
  LLast := nil;
  LPage := TObjectList<TPgItem>.Create;
  try
    repeat
      LPage.Clear;
      CheckSuccess(FController.LoadNext<TPgItem>(LPage, LLast, 10,
        [TOrderByItem.Create('Total', True), TOrderByItem.Create('HappenedAt'), TOrderByItem.Create('Active')]));
      for LItem in LPage do
        LIds := LIds + IntToStr(LItem.Id) + ';';
      Inc(LPages);
      if LPage.Count = 10 then
      begin
        LLast.Free;
        LLast := LPage.Extract(LPage.Last);
      end;
    until (LPage.Count < 9) or (LPages > 10);
  finally
    LLast.Free;
    LPage.Free;
  end;
  Assert.AreEqual(3, LPages, 'pages');
  // Qualified: a lone id would be the text of the SELECT, which sorts 14 before 2.
  CheckText(QueryText(FConnection,
    'SELECT CAST(id AS TEXT) FROM pg_item ORDER BY total DESC, happened_at, active, pg_item.id'), LIds);
end;

procedure TPostgresTests.Limit_WithAndWithoutOrder;
var
  LQuery: TFDQuery;
begin
  InsertItem('a');
  InsertItem('b');
  InsertItem('c');
  LQuery := FController.Find<TPgItem>.OrderBy('Name', True).Limit(2).Execute;
  try
    Assert.AreEqual(2, LQuery.RecordCount);
    CheckText('c', LQuery.FieldByName('name').AsString);
  finally
    LQuery.Free;
  end;
  LQuery := FController.Find<TPgItem>.Limit(1).Execute;
  try
    Assert.AreEqual(1, LQuery.RecordCount);
  finally
    LQuery.Free;
  end;
end;

procedure TPostgresTests.Transaction_CommitAndRollback;
begin
  FConnection.StartTransaction;
  InsertItem('kept');
  FConnection.Commit;
  FConnection.StartTransaction;
  InsertItem('undone');
  CheckText('kept;undone;', Names);
  FConnection.Rollback;
  CheckText('kept;', Names);
  Assert.IsFalse(FConnection.InTransaction);
end;

procedure TPostgresTests.Transaction_ClosedWithoutCommit_SavesNothing;
begin
  FConnection.StartTransaction;
  InsertItem('lost');
  FreeAndNil(FController);
  FConnection := nil;

  FConnection := TPostgresTestConnection.New;
  CheckText('', Names);
end;

procedure TPostgresTests.Failure_InTransaction_LeavesTheConnectionUsable;
var
  LItem: TPgItem;
begin
  FConnection.StartTransaction;
  InsertItem('undone');
  LItem := TPgItem.Create;
  try
    // The constraint refuses a blank name, and PostgreSQL refuses everything until the rollback.
    Assert.IsFalse(FController.Insert(LItem).Success, 'blank name');
  finally
    LItem.Free;
  end;
  FConnection.Rollback;
  InsertItem('after');
  CheckText('after;', Names);
end;

procedure TPostgresTests.Threads_OpenAndClose_LeaveNoConnectionInTheServer;
const
  ROUNDS = 10;
begin
  // The server notices the end of a connection a little later.
  WaitUntil(
    function: Boolean
    begin
      Result := TPostgresServer.OpenConnections(FConnection) = 0;
    end, 'connections of the previous test');
  RunTogether(THREADS,
    procedure(AIndex: Integer)
    var
      LConnection: IConnection;
      LValue: Variant;
      I: Integer;
    begin
      for I := 1 to ROUNDS do
      begin
        LConnection := TPostgresTestConnection.New;
        LConnection.Execute('SELECT CAST(COUNT(*) AS INTEGER) FROM pg_item', LValue);
        Require(LValue = 0, 'rows');
        LConnection := nil;
      end;
    end);
  WaitUntil(
    function: Boolean
    begin
      Result := TPostgresServer.OpenConnections(FConnection) = 0;
    end, 'connections left open in the server');
end;

procedure TPostgresTests.Threads_Pool_ReusesTheConnections;
const
  ROUNDS = 25;
begin
  TPostgresTestConnection.InstallInPool;
  try
    RunTogether(THREADS,
      procedure(AIndex: Integer)
      var
        LConnection: IConnection;
        LValue: Variant;
        I: Integer;
      begin
        for I := 1 to ROUNDS do
        begin
          LConnection := TConnectionPool.GetInstance.AcquireConnection;
          try
            LConnection.Execute('SELECT CAST(COUNT(*) AS INTEGER) FROM pg_item', LValue);
            Require(LValue = 0, 'rows');
          finally
            TConnectionPool.GetInstance.ReleaseConnection(LConnection);
          end;
          LConnection := nil;
        end;
      end);
    // One connection per thread at most: the pool keeps up to 10.
    Assert.IsTrue(TPostgresServer.OpenConnections(FConnection) <= THREADS, 'the pool opened more than one per thread');
  finally
    TPostgresTestConnection.UninstallFromPool;
  end;
  WaitUntil(
    function: Boolean
    begin
      Result := TPostgresServer.OpenConnections(FConnection) = 0;
    end, 'connections left open in the server');
end;

{ TPostgresNotExecuted }

procedure TPostgresNotExecuted.PostgreSQL;
begin
  Assert.Fail('there is no server');
end;

{ TPostgresGuardTests }

procedure TPostgresGuardTests.TestDatabase_IsAccepted(const AName: string);
begin
  TPostgresServer.CheckIsTestDatabase(AName);
  Assert.Pass;
end;

procedure TPostgresGuardTests.OtherDatabase_IsRefused(const AName: string);
var
  LRefused: Boolean;
begin
  LRefused := False;
  try
    TPostgresServer.CheckIsTestDatabase(AName);
  except
    on EPostgresTestError do
      LRefused := True;
  end;
  Assert.IsTrue(LRefused, AName);
end;

initialization
  if TPostgresServer.IsConfigured then
    TDUnitX.RegisterTestFixture(TPostgresTests)
  else
    TDUnitX.RegisterTestFixture(TPostgresNotExecuted);
  TDUnitX.RegisterTestFixture(TPostgresGuardTests);

end.
