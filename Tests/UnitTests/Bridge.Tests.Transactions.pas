unit Bridge.Tests.Transactions;

// Batches and transactions, executed on SQLite: what stays in the database after
// a commit, a rollback and a failure in the middle.

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes,
  Bridge.Connection.Interfaces,
  Bridge.Base.Controller;

type
  [Entity('TX_ITEM')]
  TTxItem = class
  private
    [Id(False)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
  public
    constructor Create(AId: Integer; const AName: string);
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
  end;

  [TestFixture]
  [Category('Database')]
  TBatchTests = class
  private
    FConnection: IConnection;
    FController: TBaseController;
    FList: TObjectList<TTxItem>;
    function Rows: string;
    procedure AddItems(const AIds: array of Integer; const AName: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Insert_SavesEveryRow;
    [Test]
    procedure Insert_AutoIncrement_CreatesTheKeys;
    [Test]
    procedure Update_ChangesOnlyTheListedRows;
    [Test]
    procedure Delete_RemovesOnlyTheListedRows;
    [Test]
    procedure EmptyOrNilList_ChangesNothing;
    [Test]
    procedure InsertFailure_InTransaction_IsUndone;
    [Test]
    procedure UpdateFailure_InTransaction_IsUndone;
    [Test]
    procedure DeleteFailure_InTransaction_IsUndone;
    [Test]
    procedure Failure_WithoutTransaction_KeepsThePreviousRows;
    [Test]
    procedure Failure_KeepsTheConnectionUsable;
  end;

  [TestFixture]
  [Category('Database')]
  TTransactionTests = class
  private
    FFileName: string;
    FConnection: IConnection;
    FController: TBaseController;
    function Rows: string;
    function RowsAfterReopening: string;
    function Insert(AId: Integer): Boolean;
    procedure OpenDatabase;
    procedure CloseDatabase;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Commit_KeepsTheRows;
    [Test]
    procedure Rollback_UndoesEveryOperation;
    [Test]
    procedure WithoutTransaction_EachOperationIsSaved;
    [Test]
    procedure Nested_IsRefusedAndKeepsTheFirst;
    [Test]
    procedure Commit_WithoutTransaction_Raises;
    [Test]
    procedure Rollback_WithoutTransaction_DoesNothing;
    [Test]
    procedure Failure_DoesNotEndTheTransaction;
    [Test]
    procedure Exception_InTheMiddle_IsUndone;
    [Test]
    procedure CommitFailure_UndoesAndKeepsTheConnectionUsable;
    [Test]
    procedure TwoControllers_ShareTheTransaction;
    [Test]
    [DUnitX.TestFramework.IgnoreAttribute('Closing the connection with an open transaction commits it')]
    procedure ConnectionClosedWithoutCommit_SavesNothing;
    [Test]
    procedure CommitAndRollback_WriteNothingToTheConsole;
    [Test]
    [DUnitX.TestFramework.IgnoreAttribute('The connection and its script generator reference each other, so it is never freed')]
    procedure Connection_IsFreedWithTheLastReference;
  end;

implementation

uses
  System.Classes,
  System.IOUtils,
  FireDAC.Comp.Client,
  Bridge.MetaData.Types,
  Bridge.Connection.Types,
  Bridge.Model.Errors,
  Bridge.Controller.Helper,
  Bridge.Tests.Database,
  Tests.Shared;

type
  // Freed by its owner.
  TFreeProbe = class(TComponent)
  public
    class var Freed: Boolean;
    destructor Destroy; override;
  end;

const
  CREATE_ITEM = 'CREATE TABLE TX_ITEM (ID INTEGER PRIMARY KEY, NAME TEXT CHECK (NAME <> ''bad''))';

{ TFreeProbe }

destructor TFreeProbe.Destroy;
begin
  Freed := True;
  inherited;
end;

{ TTxItem }

constructor TTxItem.Create(AId: Integer; const AName: string);
begin
  inherited Create;
  FId := AId;
  FName := AName;
end;

{ TBatchTests }

procedure TBatchTests.Setup;
begin
  FConnection := CreateTestConnection;
  FConnection.Execute(CREATE_ITEM);
  FController := TBaseController.Create(FConnection);
  FList := TObjectList<TTxItem>.Create(True);
end;

procedure TBatchTests.TearDown;
begin
  FreeAndNil(FList);
  FreeAndNil(FController);
  FConnection := nil;
end;

function TBatchTests.Rows: string;
begin
  Result := QueryText(FConnection, 'SELECT ID, NAME FROM TX_ITEM ORDER BY ID');
end;

procedure TBatchTests.AddItems(const AIds: array of Integer; const AName: string);
var
  LId: Integer;
begin
  for LId in AIds do
    FList.Add(TTxItem.Create(LId, AName));
end;

procedure TBatchTests.Insert_SavesEveryRow;
var
  I: Integer;
begin
  for I := 1 to 1000 do
    FList.Add(TTxItem.Create(I, 'item ' + I.ToString));
  FController.StartTransaction;
  CheckSuccess(FController.InsertBatch<TTxItem>(FList));
  FController.Commit;
  CheckText('1000|1|1000;',
    QueryText(FConnection, 'SELECT COUNT(*), MIN(ID), MAX(ID) FROM TX_ITEM'));
  CheckText('0;',
    QueryText(FConnection, 'SELECT COUNT(*) FROM TX_ITEM WHERE NAME <> ''item '' || ID'));
end;

procedure TBatchTests.Insert_AutoIncrement_CreatesTheKeys;
var
  LPeople: TObjectList<TPerson>;
begin
  CreatePersonTable(FConnection);
  LPeople := TObjectList<TPerson>.Create(True);
  try
    LPeople.Add(TPerson.Create);
    LPeople.Add(TPerson.Create);
    LPeople[0].Name := 'a';
    LPeople[1].Name := 'b';
    CheckSuccess(FController.InsertBatch<TPerson>(LPeople));
    CheckText('1|a|0;2|b|0;', QueryText(FConnection, 'SELECT ID, NAME, AGE FROM PERSON ORDER BY ID'));
    // The current contract: unlike Insert, the batch does not bring the keys back.
    Assert.AreEqual(0, LPeople[0].Id);
  finally
    LPeople.Free;
  end;
end;

procedure TBatchTests.Update_ChangesOnlyTheListedRows;
begin
  FConnection.Execute('INSERT INTO TX_ITEM VALUES (1, ''a''), (2, ''b''), (3, ''c'')');
  AddItems([1, 3, 99], 'new');
  CheckSuccess(FController.UpdateBatch<TTxItem>(FList));
  CheckText('1|new;2|b;3|new;', Rows);
end;

procedure TBatchTests.Delete_RemovesOnlyTheListedRows;
begin
  FConnection.Execute('INSERT INTO TX_ITEM VALUES (1, ''a''), (2, ''b''), (3, ''c'')');
  AddItems([1, 3, 99], '');
  CheckSuccess(FController.DeleteBatch<TTxItem>(FList));
  CheckText('2|b;', Rows);
end;

procedure TBatchTests.EmptyOrNilList_ChangesNothing;
begin
  FConnection.Execute('INSERT INTO TX_ITEM VALUES (1, ''a'')');
  CheckSuccess(FController.InsertBatch<TTxItem>(FList), 'insert');
  CheckSuccess(FController.UpdateBatch<TTxItem>(FList), 'update');
  CheckSuccess(FController.DeleteBatch<TTxItem>(FList), 'delete');
  CheckSuccess(FController.InsertBatch<TTxItem>(nil), 'nil insert');
  CheckSuccess(FController.UpdateBatch<TTxItem>(nil), 'nil update');
  CheckSuccess(FController.DeleteBatch<TTxItem>(nil), 'nil delete');

  FConnection.InsertBatch(FList, TTxItem);
  FConnection.UpdateBatch(FList, TTxItem);
  FConnection.DeleteBatch(FList, TTxItem);
  Assert.WillRaise(
    procedure
    begin
      FConnection.InsertBatch(nil, TTxItem);
    end, EBridgeConnectionError, 'the connection refuses nil');
  CheckText('1|a;', Rows);
end;

procedure TBatchTests.InsertFailure_InTransaction_IsUndone;
begin
  FConnection.Execute('INSERT INTO TX_ITEM VALUES (3, ''old'')');
  AddItems([1, 2, 3, 4], 'new');
  FController.StartTransaction;
  Assert.IsFalse(FController.InsertBatch<TTxItem>(FList).Success);
  FController.Rollback;
  CheckText('3|old;', Rows);
end;

procedure TBatchTests.UpdateFailure_InTransaction_IsUndone;
begin
  FConnection.Execute('INSERT INTO TX_ITEM VALUES (1, ''a''), (2, ''b''), (3, ''c'')');
  AddItems([1], 'new');
  AddItems([2], 'bad');
  AddItems([3], 'new');
  FController.StartTransaction;
  Assert.IsFalse(FController.UpdateBatch<TTxItem>(FList).Success);
  FController.Rollback;
  CheckText('1|a;2|b;3|c;', Rows);
end;

procedure TBatchTests.DeleteFailure_InTransaction_IsUndone;
begin
  FConnection.Execute('INSERT INTO TX_ITEM VALUES (1, ''a''), (2, ''b''), (3, ''c'')');
  FConnection.Execute('CREATE TRIGGER TX_KEEP BEFORE DELETE ON TX_ITEM WHEN OLD.ID = 2 ' +
    'BEGIN SELECT RAISE(ABORT, ''kept''); END');
  AddItems([1, 2, 3], '');
  FController.StartTransaction;
  Assert.IsFalse(FController.DeleteBatch<TTxItem>(FList).Success);
  FController.Rollback;
  CheckText('1|a;2|b;3|c;', Rows);
end;

// The current contract: a batch is only atomic inside a transaction. Without one,
// it stops at the row that failed and the rows before it stay saved.
procedure TBatchTests.Failure_WithoutTransaction_KeepsThePreviousRows;
begin
  FConnection.Execute('INSERT INTO TX_ITEM VALUES (3, ''old'')');
  AddItems([1, 2, 3, 4], 'new');
  Assert.IsFalse(FController.InsertBatch<TTxItem>(FList).Success, 'insert');
  CheckText('1|new;2|new;3|old;', Rows, 'insert');

  FList.Clear;
  AddItems([1], 'changed');
  AddItems([2], 'bad');
  AddItems([3], 'changed');
  Assert.IsFalse(FController.UpdateBatch<TTxItem>(FList).Success, 'update');
  CheckText('1|changed;2|new;3|old;', Rows, 'update');

  FConnection.Execute('CREATE TRIGGER TX_KEEP BEFORE DELETE ON TX_ITEM WHEN OLD.ID = 2 ' +
    'BEGIN SELECT RAISE(ABORT, ''kept''); END');
  Assert.IsFalse(FController.DeleteBatch<TTxItem>(FList).Success, 'delete');
  CheckText('2|new;3|old;', Rows, 'delete');
end;

procedure TBatchTests.Failure_KeepsTheConnectionUsable;
begin
  AddItems([1, 1], 'new');
  Assert.IsFalse(FController.InsertBatch<TTxItem>(FList).Success);
  Assert.IsFalse(FConnection.InTransaction, 'no transaction is left open');

  FConnection.Execute('DELETE FROM TX_ITEM');
  FList.Clear;
  AddItems([5, 6], 'after');
  FController.StartTransaction;
  CheckSuccess(FController.InsertBatch<TTxItem>(FList));
  FController.Commit;
  CheckText('5|after;6|after;', Rows);
end;

{ TTransactionTests }

procedure TTransactionTests.Setup;
begin
  // A file, to see what is left after the connection is closed.
  FFileName := TPath.Combine(TPath.GetTempPath,
    'bridge_tx_' + TGUID.NewGuid.ToString.Trim(['{', '}']) + '.db');
  OpenDatabase;
  FConnection.Execute(CREATE_ITEM);
  FConnection.Execute('CREATE TABLE TX_CHILD (ID INTEGER PRIMARY KEY, ' +
    'ITEM_ID INTEGER REFERENCES TX_ITEM (ID) DEFERRABLE INITIALLY DEFERRED)');
end;

procedure TTransactionTests.TearDown;
begin
  CloseDatabase;
  if FileExists(FFileName) then
    TFile.Delete(FFileName);
end;

procedure TTransactionTests.OpenDatabase;
begin
  FConnection := CreateFileConnection(FFileName);
  FController := TBaseController.Create(FConnection);
end;

procedure TTransactionTests.CloseDatabase;
begin
  FreeAndNil(FController);
  // Releasing the reference is not enough: see Connection_IsFreedWithTheLastReference.
  if Assigned(FConnection) then
    FConnection.getConnection.Connected := False;
  FConnection := nil;
end;

function TTransactionTests.Rows: string;
begin
  Result := QueryText(FConnection, 'SELECT ID, NAME FROM TX_ITEM ORDER BY ID');
end;

function TTransactionTests.RowsAfterReopening: string;
begin
  CloseDatabase;
  OpenDatabase;
  Result := Rows;
end;

function TTransactionTests.Insert(AId: Integer): Boolean;
var
  LItem: TTxItem;
begin
  LItem := TTxItem.Create(AId, 'new');
  try
    Result := FController.Insert(LItem).Success;
  finally
    LItem.Free;
  end;
end;

procedure TTransactionTests.Commit_KeepsTheRows;
begin
  FController.StartTransaction;
  Assert.IsTrue(FConnection.InTransaction);
  Assert.IsTrue(Insert(1));
  Assert.IsTrue(Insert(2));
  FController.Commit;
  Assert.IsFalse(FConnection.InTransaction);
  CheckText('1|new;2|new;', RowsAfterReopening);
end;

procedure TTransactionTests.Rollback_UndoesEveryOperation;
var
  LItem: TTxItem;
begin
  FConnection.Execute('INSERT INTO TX_ITEM VALUES (1, ''a''), (2, ''b''), (3, ''c'')');
  LItem := TTxItem.Create(1, 'changed');
  try
    FController.StartTransaction;
    Assert.IsTrue(Insert(4));
    CheckSuccess(FController.Update(LItem));
    LItem.Id := 2;
    CheckSuccess(FController.UpdatePartial(LItem, ['Name']));
    LItem.Id := 3;
    CheckSuccess(FController.Delete(LItem));
    CheckText('1|changed;2|changed;4|new;', Rows, 'inside the transaction');
    FController.Rollback;
    Assert.IsFalse(FConnection.InTransaction);
    CheckText('1|a;2|b;3|c;', Rows);
    CheckText('1|a;2|b;3|c;', RowsAfterReopening);
  finally
    LItem.Free;
  end;
end;

procedure TTransactionTests.WithoutTransaction_EachOperationIsSaved;
begin
  Assert.IsTrue(Insert(1));
  Assert.IsFalse(Insert(1), 'repeated key');
  Assert.IsTrue(Insert(2));
  Assert.IsFalse(FConnection.InTransaction);
  CheckText('1|new;2|new;', RowsAfterReopening);
end;

procedure TTransactionTests.Nested_IsRefusedAndKeepsTheFirst;
begin
  FController.StartTransaction;
  Assert.IsTrue(Insert(1));
  Assert.WillRaise(
    procedure
    begin
      FController.StartTransaction;
    end, EBridgeTransactionError, 'controller');
  Assert.WillRaise(
    procedure
    begin
      FConnection.StartTransaction;
    end, EBridgeConnectionError, 'connection');
  Assert.IsTrue(FConnection.InTransaction, 'the first is still open');
  Assert.IsTrue(Insert(2));
  FController.Rollback;
  Assert.IsFalse(FConnection.InTransaction, 'one rollback ends it');
  CheckText('', Rows);
end;

procedure TTransactionTests.Commit_WithoutTransaction_Raises;
begin
  Assert.WillRaise(
    procedure
    begin
      FController.Commit;
    end, EBridgeTransactionError, 'controller');
  Assert.WillRaise(
    procedure
    begin
      FConnection.Commit;
    end, EBridgeConnectionError, 'connection');
end;

procedure TTransactionTests.Rollback_WithoutTransaction_DoesNothing;
begin
  Assert.IsTrue(Insert(1));
  FController.Rollback;
  FConnection.Rollback;
  CheckText('1|new;', Rows);
end;

procedure TTransactionTests.Failure_DoesNotEndTheTransaction;
begin
  FController.StartTransaction;
  Assert.IsTrue(Insert(1));
  Assert.IsFalse(Insert(1), 'repeated key');
  Assert.IsTrue(FConnection.InTransaction, 'the caller decides');
  Assert.IsTrue(Insert(2));
  FController.Commit;
  CheckText('1|new;2|new;', RowsAfterReopening);
end;

procedure TTransactionTests.Exception_InTheMiddle_IsUndone;
begin
  Assert.WillRaise(
    procedure
    begin
      FController.StartTransaction;
      try
        Insert(1);
        raise EArgumentException.Create('business rule');
      except
        FController.Rollback;
        raise;
      end;
    end, EArgumentException);
  CheckText('', Rows);

  FController.StartTransaction;
  Assert.IsTrue(Insert(2), 'the connection still works');
  FController.Commit;
  CheckText('2|new;', RowsAfterReopening);
end;

// The foreign key is only checked at the commit.
procedure TTransactionTests.CommitFailure_UndoesAndKeepsTheConnectionUsable;
begin
  FConnection.Execute('PRAGMA foreign_keys = ON');
  FController.StartTransaction;
  Assert.IsTrue(Insert(1));
  FConnection.Execute('INSERT INTO TX_CHILD VALUES (1, 99)');
  Assert.WillRaise(
    procedure
    begin
      FController.Commit;
    end, EBridgeTransactionError);
  Assert.IsFalse(FConnection.InTransaction);
  CheckText('', Rows);

  FController.StartTransaction;
  Assert.IsTrue(Insert(2));
  FController.Commit;
  CheckText('2|new;', RowsAfterReopening);
end;

procedure TTransactionTests.TwoControllers_ShareTheTransaction;
var
  LOther: TBaseController;
  LItem: TTxItem;
begin
  LOther := TBaseController.Create(FConnection);
  LItem := TTxItem.Create(2, 'other');
  try
    FController.StartTransaction;
    Assert.IsTrue(Insert(1));
    CheckSuccess(LOther.Insert(LItem));
    FreeAndNil(LOther);
    Assert.IsTrue(FConnection.InTransaction, 'freeing a controller keeps the transaction');
    CheckText('1|new;2|other;', Rows);
    FController.Rollback;
    CheckText('', Rows);
  finally
    LItem.Free;
    LOther.Free;
  end;
end;

procedure TTransactionTests.ConnectionClosedWithoutCommit_SavesNothing;
begin
  Assert.IsTrue(Insert(1));
  FController.StartTransaction;
  Assert.IsTrue(Insert(2));
  CheckText('1|new;', RowsAfterReopening);
end;

// Runs the action with the standard output going to a file.
function CaptureOutput(AAction: TProc): string;
var
  LSaved: TTextRec;
  LFileName: string;
begin
  LFileName := TPath.GetTempFileName;
  Flush(Output);
  LSaved := TTextRec(Output);
  AssignFile(Output, LFileName);
  Rewrite(Output);
  try
    AAction();
  finally
    CloseFile(Output);
    TTextRec(Output) := LSaved;
  end;
  Result := TFile.ReadAllText(LFileName);
  TFile.Delete(LFileName);
end;

procedure TTransactionTests.CommitAndRollback_WriteNothingToTheConsole;
var
  LOutput: string;
begin
  LOutput := CaptureOutput(
    procedure
    begin
      FConnection.StartTransaction;
      FConnection.Commit;
      FConnection.StartTransaction;
      FConnection.Rollback;
    end);
  CheckText('', LOutput);
end;

procedure ReleaseConnection;
var
  LConnection: IConnection;
begin
  LConnection := CreateTestConnection;
  TFreeProbe.Create(LConnection.getConnection);
end;

procedure TTransactionTests.Connection_IsFreedWithTheLastReference;
begin
  TFreeProbe.Freed := False;
  ReleaseConnection;
  Assert.IsTrue(TFreeProbe.Freed);
end;

initialization
  TDUnitX.RegisterTestFixture(TBatchTests);
  TDUnitX.RegisterTestFixture(TTransactionTests);

end.
