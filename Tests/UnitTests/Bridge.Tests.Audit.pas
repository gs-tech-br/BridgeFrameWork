unit Bridge.Tests.Audit;

// [Audit] executed on SQLite: what goes into AUDIT_LOG and what is undone with
// the operation.

interface

uses
  System.Variants,
  System.Generics.Collections,
  DUnitX.TestFramework,
  Bridge.Lazy,
  Bridge.MetaData.Attributes,
  Bridge.Connection.Interfaces,
  Bridge.Base.Controller,
  Tests.Shared;

type
  // Attributes on the properties, as in the entity of the audit log.
  [Entity('AUDITED')]
  [Audit]
  TAudited = class
  private
    FId: Integer;
    FName: string;
    FNote: string;
  public
    [Id(False)]
    [Column('ID')]
    property Id: Integer read FId write FId;
    [Column('NAME', 20, False)]
    property Name: string read FName write FName;
    [Column('NOTE')]
    property Note: string read FNote write FNote;
  end;

  [Entity('AUDITED_CODE')]
  [Audit]
  TAuditedCode = class
  private
    [Id(False)]
    [Column('CODE')]
    FCode: string;
    [Column('NAME')]
    FName: string;
  public
    property Code: string read FCode write FCode;
    property Name: string read FName write FName;
  end;

  [Entity('AUDITED_COMPANY')]
  [Audit]
  TAuditedCompany = class
  private
    [CompositeKey]
    [Column('COMPANY_ID')]
    FCompanyId: Integer;
    [Id(False)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
  public
    property CompanyId: Integer read FCompanyId write FCompanyId;
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
  end;

  [Entity('AUDITED_SOFT')]
  [Audit]
  TAuditedSoft = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
    [Column('DELETED')]
    [SoftDelete(1, 0)]
    FDeleted: Integer;
  public
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property Deleted: Integer read FDeleted write FDeleted;
  end;

  // Its constructor creates the relationship.
  [Entity('AUDITED_CHILD')]
  [Audit]
  TAuditedChild = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
    [Column('PERSON_ID')]
    FPersonId: Integer;
    [BelongsTo('PERSON_ID')]
    FPerson: TLazy<TPerson>;
  public
    constructor Create;
    destructor Destroy; override;
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property PersonId: Integer read FPersonId write FPersonId;
    property Person: TLazy<TPerson> read FPerson;
  end;

  // Creates a new id at each call, like a sequence.
  TSequenceController = class(TBaseController)
  private
    FNext: Integer;
  protected
    function GetCustomId(Sender: TObject): Variant; override;
  end;

  [TestFixture]
  [Category('Database')]
  TAuditTests = class
  private
    FConnection: IConnection;
    FController: TBaseController;
    FItem: TAudited;
    function Log: string;
    function OldValue: string;
    function NewValue: string;
    procedure InsertItem(AId: Integer; const AName: string);
    procedure CheckHas(const AText, AValue: string);
    procedure CheckHasNot(const AText, AValue: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Insert_LogsTheNewValueAndTheUser;
    [Test]
    procedure Update_LogsBothValues;
    [Test]
    procedure Delete_LogsTheOldValue;
    [Test]
    procedure Update_PreviousNull_IsNotTakenFromTheNewValue;
    [Test]
    procedure Rollback_UndoesTheLogToo;
    [Test]
    procedure Commit_KeepsTheLogToo;
    [Test]
    procedure RefusedOperation_IsNotLogged;
    [Test]
    procedure LogFailure_DoesNotRefuseTheOperation;
    [Test]
    procedure TextKey_UpdateAndDeleteAreLogged;
    [Test]
    procedure CompositeKey_LogsTheRowOfTheCompany;
    [Test]
    procedure CustomId_IsNotCreatedOnDelete;
    [Test]
    procedure SoftDelete_IsLoggedAsDelete;
    [Test]
    procedure Relationship_DoesNotPreventTheLog;
    [Test]
    procedure PatchRestoreAndBatches_AreNotLogged;
    [Test]
    procedure EntityWithoutAudit_IsNotLogged;
    [Test]
    procedure AuditController_ReadsTheLog;
  end;

implementation

uses
  System.SysUtils,
  System.StrUtils,
  FireDAC.Comp.Client,
  Bridge.MetaData.Types,
  Bridge.Connection.Types,
  Bridge.Controller.Helper,
  Bridge.Controller.Registry,
  Bridge.Audit.Entity,
  Bridge.Audit.Controller,
  Bridge.Tests.Database;

{ TAuditedChild }

constructor TAuditedChild.Create;
begin
  inherited Create;
  FPerson := TLazy<TPerson>.Create;
end;

destructor TAuditedChild.Destroy;
begin
  FPerson.Free;
  inherited;
end;

{ TSequenceController }

function TSequenceController.GetCustomId(Sender: TObject): Variant;
begin
  Inc(FNext);
  Result := FNext;
end;

{ TAuditTests }

procedure TAuditTests.Setup;
begin
  FConnection := CreateTestConnection;
  FConnection.Execute('CREATE TABLE AUDIT_LOG (ID INTEGER PRIMARY KEY AUTOINCREMENT, TABLE_NAME TEXT, ' +
    'RECORD_ID TEXT, ACTION TEXT, OLD_VALUE TEXT, NEW_VALUE TEXT, USER_ID TEXT, USER_NAME TEXT, CREATED_AT DATETIME)');
  FConnection.Execute('CREATE TABLE AUDITED (ID INTEGER PRIMARY KEY, NAME TEXT, NOTE TEXT)');
  FConnection.Execute('CREATE TABLE AUDITED_CODE (CODE TEXT PRIMARY KEY, NAME TEXT)');
  FConnection.Execute('CREATE TABLE AUDITED_COMPANY (COMPANY_ID INTEGER, ID INTEGER, NAME TEXT)');
  FConnection.Execute('CREATE TABLE AUDITED_SOFT (ID INTEGER PRIMARY KEY, NAME TEXT, DELETED INTEGER)');
  FConnection.Execute('CREATE TABLE AUDITED_CHILD (ID INTEGER PRIMARY KEY, NAME TEXT, PERSON_ID INTEGER)');
  FController := TBaseController.Create(FConnection);
  FItem := TAudited.Create;
end;

procedure TAuditTests.TearDown;
begin
  FreeAndNil(FItem);
  FreeAndNil(FController);
  FConnection := nil;
end;

function TAuditTests.Log: string;
begin
  Result := QueryText(FConnection, 'SELECT TABLE_NAME, RECORD_ID, ACTION FROM AUDIT_LOG ORDER BY ID');
end;

function TAuditTests.OldValue: string;
begin
  Result := QueryText(FConnection, 'SELECT OLD_VALUE FROM AUDIT_LOG ORDER BY ID DESC LIMIT 1');
end;

function TAuditTests.NewValue: string;
begin
  Result := QueryText(FConnection, 'SELECT NEW_VALUE FROM AUDIT_LOG ORDER BY ID DESC LIMIT 1');
end;

procedure TAuditTests.InsertItem(AId: Integer; const AName: string);
begin
  FItem.Id := AId;
  FItem.Name := AName;
  CheckSuccess(FController.Insert(FItem), 'insert');
end;

procedure TAuditTests.CheckHas(const AText, AValue: string);
begin
  Assert.IsTrue(ContainsStr(AValue, AText), AText + ' is not in ' + AValue);
end;

procedure TAuditTests.CheckHasNot(const AText, AValue: string);
begin
  Assert.IsFalse(ContainsStr(AValue, AText), AText + ' is in ' + AValue);
end;

procedure TAuditTests.Insert_LogsTheNewValueAndTheUser;
begin
  FController.SetAuditUser('U1', 'Test User');
  InsertItem(100, 'first'#$00E7);
  CheckText('AUDITED|100|INSERT;', Log);
  CheckText('U1|Test User|1;', QueryText(FConnection,
    'SELECT USER_ID, USER_NAME, CREATED_AT > ''2020-01-01'' FROM AUDIT_LOG'));
  CheckHas('"first', NewValue);
  CheckText(';', OldValue, 'there is no old value');
end;

procedure TAuditTests.Update_LogsBothValues;
begin
  InsertItem(100, 'before');
  FController.SetAuditUser('U2', 'Updater');
  FItem.Name := 'after';
  CheckSuccess(FController.Update(FItem));
  CheckText('AUDITED|100|INSERT;AUDITED|100|UPDATE;', Log);
  CheckText('U2;', QueryText(FConnection, 'SELECT USER_ID FROM AUDIT_LOG WHERE ACTION = ''UPDATE'''));
  CheckHas('"before"', OldValue);
  CheckHasNot('"after"', OldValue);
  CheckHas('"after"', NewValue);
end;

procedure TAuditTests.Delete_LogsTheOldValue;
begin
  InsertItem(100, 'saved');
  // The log shows the row of the database, not the object received.
  FItem.Name := 'only in memory';
  CheckSuccess(FController.Delete(FItem));
  CheckText('AUDITED|100|INSERT;AUDITED|100|DELETE;', Log);
  CheckHas('"saved"', OldValue);
  CheckText(';', NewValue);
  CheckText('0;', QueryText(FConnection, 'SELECT COUNT(*) FROM AUDITED'));
end;

procedure TAuditTests.Update_PreviousNull_IsNotTakenFromTheNewValue;
begin
  FConnection.Execute('INSERT INTO AUDITED (ID, NAME, NOTE) VALUES (1, ''a'', NULL)');
  FItem.Id := 1;
  FItem.Name := 'a';
  FItem.Note := 'filled now';
  CheckSuccess(FController.Update(FItem));
  CheckHas('filled now', NewValue);
  CheckHasNot('filled now', OldValue);
end;

procedure TAuditTests.Rollback_UndoesTheLogToo;
begin
  InsertItem(1, 'kept');
  FController.StartTransaction;
  FItem.Name := 'changed';
  CheckSuccess(FController.Update(FItem));
  InsertItem(2, 'other');
  CheckSuccess(FController.Delete(FItem));
  FController.Rollback;
  CheckText('AUDITED|1|INSERT;', Log);
  CheckText('1|kept;', QueryText(FConnection, 'SELECT ID, NAME FROM AUDITED'));
end;

procedure TAuditTests.Commit_KeepsTheLogToo;
begin
  FController.StartTransaction;
  InsertItem(1, 'a');
  CheckSuccess(FController.Delete(FItem));
  FController.Commit;
  CheckText('AUDITED|1|INSERT;AUDITED|1|DELETE;', Log);
end;

procedure TAuditTests.RefusedOperation_IsNotLogged;
begin
  InsertItem(1, 'a');
  Assert.IsFalse(FController.Insert(FItem).Success, 'repeated key');
  FItem.Name := '';
  Assert.IsFalse(FController.Update(FItem).Success, 'required field');
  CheckText('AUDITED|1|INSERT;', Log);
end;

// The current contract: the operation is saved even if the log is not.
procedure TAuditTests.LogFailure_DoesNotRefuseTheOperation;
begin
  FConnection.Execute('DROP TABLE AUDIT_LOG');
  InsertItem(1, 'a');
  FItem.Name := 'b';
  CheckSuccess(FController.Update(FItem), 'update');
  CheckText('1|b;', QueryText(FConnection, 'SELECT ID, NAME FROM AUDITED'));
  CheckSuccess(FController.Delete(FItem), 'delete');
  CheckText('0;', QueryText(FConnection, 'SELECT COUNT(*) FROM AUDITED'));
end;

procedure TAuditTests.TextKey_UpdateAndDeleteAreLogged;
var
  LItem: TAuditedCode;
begin
  LItem := TAuditedCode.Create;
  try
    LItem.Code := 'AB-1';
    LItem.Name := 'before';
    CheckSuccess(FController.Insert(LItem), 'insert');
    LItem.Name := 'after';
    CheckSuccess(FController.Update(LItem), 'update');
    CheckHas('"before"', OldValue);
    CheckSuccess(FController.Delete(LItem), 'delete');
    CheckHas('"after"', OldValue);
    CheckText('AUDITED_CODE|AB-1|INSERT;AUDITED_CODE|AB-1|UPDATE;AUDITED_CODE|AB-1|DELETE;', Log);
  finally
    LItem.Free;
  end;
end;

procedure TAuditTests.CompositeKey_LogsTheRowOfTheCompany;
var
  LItem: TAuditedCompany;
begin
  FConnection.Execute('INSERT INTO AUDITED_COMPANY VALUES (1, 5, ''secret of 1''), (2, 5, ''row of 2'')');
  LItem := TAuditedCompany.Create;
  try
    LItem.CompanyId := 2;
    LItem.Id := 5;
    LItem.Name := 'new';
    CheckSuccess(FController.Update(LItem), 'update');
    CheckHas('"row of 2"', OldValue);
    CheckHasNot('secret of 1', OldValue);
    CheckSuccess(FController.Delete(LItem), 'delete');
    CheckHas('"new"', OldValue);
    CheckHasNot('secret of 1', OldValue);
    CheckText('1|5|secret of 1;', QueryText(FConnection, 'SELECT * FROM AUDITED_COMPANY'));
  finally
    LItem.Free;
  end;
end;

procedure TAuditTests.CustomId_IsNotCreatedOnDelete;
var
  LController: TSequenceController;
begin
  LController := TSequenceController.Create(FConnection);
  try
    FItem.Name := 'one';
    CheckSuccess(LController.Insert(FItem));
    Assert.AreEqual(1, FItem.Id);
    FItem.Id := 0;
    FItem.Name := 'two';
    CheckSuccess(LController.Insert(FItem));

    FItem.Id := 1;
    FItem.Name := 'only in memory';
    CheckSuccess(LController.Delete(FItem));
    CheckHas('"one"', OldValue);
    Assert.AreEqual(2, LController.FNext, 'the sequence did not advance');
  finally
    LController.Free;
  end;
end;

procedure TAuditTests.SoftDelete_IsLoggedAsDelete;
var
  LItem: TAuditedSoft;
begin
  FConnection.Execute('INSERT INTO AUDITED_SOFT VALUES (1, ''a'', 0)');
  LItem := TAuditedSoft.Create;
  try
    Assert.IsTrue(FController.Load(LItem, 1));
    CheckSuccess(FController.Delete(LItem));
    CheckText('AUDITED_SOFT|1|DELETE;', Log);
    CheckHas('"a"', OldValue);
    CheckText('1|a|1;', QueryText(FConnection, 'SELECT * FROM AUDITED_SOFT'));
  finally
    LItem.Free;
  end;
end;

procedure TAuditTests.Relationship_DoesNotPreventTheLog;
var
  LItem: TAuditedChild;
begin
  FConnection.Execute('INSERT INTO AUDITED_CHILD VALUES (1, ''before'', 0)');
  LItem := TAuditedChild.Create;
  try
    Assert.IsTrue(FController.Load(LItem, 1));
    LItem.Name := 'after';
    CheckSuccess(FController.Update(LItem), 'update');
    CheckHas('"before"', OldValue);
    CheckSuccess(FController.Delete(LItem), 'delete');
    CheckText('AUDITED_CHILD|1|UPDATE;AUDITED_CHILD|1|DELETE;', Log);
  finally
    LItem.Free;
  end;
end;

// The current contract: only Insert, Update and Delete are audited.
procedure TAuditTests.PatchRestoreAndBatches_AreNotLogged;
var
  LItem: TAuditedSoft;
  LList: TObjectList<TAuditedSoft>;
begin
  FConnection.Execute('INSERT INTO AUDITED_SOFT VALUES (1, ''a'', 0)');
  LList := TObjectList<TAuditedSoft>.Create(True);
  try
    LItem := TAuditedSoft.Create;
    LList.Add(LItem);
    LItem.Id := 1;
    LItem.Name := 'patched';
    CheckSuccess(FController.UpdatePartial(LItem, ['Name']), 'patch');
    CheckText('1|patched|0;', QueryText(FConnection, 'SELECT * FROM AUDITED_SOFT'));
    CheckSuccess(FController.Restore(LItem), 'restore');
    CheckSuccess(FController.UpdateBatch<TAuditedSoft>(LList), 'update batch');
    CheckSuccess(FController.DeleteBatch<TAuditedSoft>(LList), 'delete batch');
    CheckSuccess(FController.InsertBatch<TAuditedSoft>(LList), 'insert batch');
    CheckText('', Log);
  finally
    LList.Free;
  end;
end;

procedure TAuditTests.EntityWithoutAudit_IsNotLogged;
var
  LPerson: TPerson;
begin
  CreatePersonTable(FConnection);
  LPerson := TPerson.Create;
  try
    CheckSuccess(FController.Insert(LPerson));
    CheckSuccess(FController.Update(LPerson));
    CheckSuccess(FController.Delete(LPerson));
    CheckText('', Log);
  finally
    LPerson.Free;
  end;
end;

procedure TAuditTests.AuditController_ReadsTheLog;
var
  LController: TAuditController;
  LList: TObjectList<TAuditLog>;
  LCriteria: TList<TCriterion>;
  LQuery: TFDQuery;
begin
  InsertItem(1, 'a');
  InsertItem(2, 'b');
  LController := TAuditController.Create(FConnection);
  LList := TObjectList<TAuditLog>.Create(True);
  LCriteria := TList<TCriterion>.Create;
  try
    LCriteria.Add(TCriterion.Create('RECORD_ID', coEqual, '2'));
    Assert.IsTrue(LController.LoadList(LList, LCriteria));
    Assert.AreEqual(1, LList.Count);
    CheckText('AUDITED', LList[0].TableName);
    CheckText('INSERT', LList[0].Action);
    Assert.IsTrue(Abs(Now - LList[0].CreatedAt) < 1, 'date of the log');

    LQuery := LController.Find.Where('TABLE_NAME', 'AUDITED').And_.Where('RECORD_ID', '1').Execute;
    try
      Assert.AreEqual(1, LQuery.RecordCount);
    finally
      LQuery.Free;
    end;
  finally
    LCriteria.Free;
    LList.Free;
    LController.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TAuditTests);

end.
