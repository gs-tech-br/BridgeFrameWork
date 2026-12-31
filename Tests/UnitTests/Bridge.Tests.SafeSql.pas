unit Bridge.Tests.SafeSql;

// IN criteria and writes without [Id], executed on SQLite in memory: which rows
// come back and which rows change.

interface

uses
  System.Generics.Collections,
  DUnitX.TestFramework,
  FireDAC.Comp.Client,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Types,
  Bridge.MetaData.Attributes,
  Bridge.Model.Interfaces;

type
  [Entity('SAFE_ITEM')]
  TSafeItem = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
    [Column('QTY')]
    FQuantity: Integer;
  public
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property Quantity: Integer read FQuantity write FQuantity;
  end;

  // The key of the company, without the key of the row.
  [Entity('SAFE_COMPANY')]
  TSafeCompanyItem = class
  private
    [CompositeKey]
    [Column('COMPANY_ID')]
    FIdCompany: Integer;
    [Column('NAME')]
    FName: string;
    [Column('DELETED')]
    FDeleted: Integer;
  public
    property IdCompany: Integer read FIdCompany write FIdCompany;
    property Name: string read FName write FName;
    property Deleted: Integer read FDeleted write FDeleted;
  end;

  [Entity('SAFE_COMPANY')]
  TSafeSoftItem = class
  private
    [CompositeKey]
    [Column('COMPANY_ID')]
    FIdCompany: Integer;
    [Column('NAME')]
    FName: string;
    [Column('DELETED')]
    [SoftDelete(1, 5)]
    FDeleted: Integer;
  public
    property IdCompany: Integer read FIdCompany write FIdCompany;
    property Name: string read FName write FName;
    property Deleted: Integer read FDeleted write FDeleted;
  end;

  [TestFixture]
  [Category('Security')]
  TSafeInTests = class
  private
    FConnection: IConnection;
    FModel: IModel;
    function Ids(AQuery: TFDQuery): string;
    procedure CheckIn(const AColumn: string; const AValue: Variant; const AIds: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Array_FindsTheRows;
    [Test]
    procedure Text_FindsTheRows;
    [Test]
    procedure WithoutValues_FindsNothing;
    [Test]
    procedure Injection_IsOnlyAValue;
    [Test]
    procedure Find_WithOtherCriteria_KeepsTheParameters;
    [Test]
    procedure QueryBuilder_Group_FindsTheRows;
  end;

  [TestFixture]
  [Category('Security')]
  TSafeWriteTests = class
  private
    FConnection: IConnection;
    FModel: IModel;
    procedure CheckRefused(AAction: TTestLocalMethod; const AName: string);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure WithoutId_NoRowChanges;
    [Test]
    procedure WithoutId_SoftDeleteAndRestore_NoRowChanges;
    [Test]
    procedure WithoutId_Batch_NoRowChanges;
    [Test]
    procedure WithoutId_InsertBatchAndRead_Work;
  end;

implementation

uses
  System.SysUtils,
  System.Variants,
  Bridge.Base.Model,
  Bridge.Controller.Interfaces,
  Bridge.Controller.QueryBuilder,
  Tests.Shared;

const
  ALL_ROWS = '1:a:0;1:b:0;2:c:0;';

function Rows(AConnection: IConnection): string;
var
  LQuery: TFDQuery;
begin
  Result := '';
  LQuery := AConnection.CreateDataSet('SELECT * FROM SAFE_COMPANY ORDER BY NAME');
  try
    LQuery.Open;
    while not LQuery.Eof do
    begin
      Result := Result + LQuery.FieldByName('COMPANY_ID').AsString + ':' +
        LQuery.FieldByName('NAME').AsString + ':' + LQuery.FieldByName('DELETED').AsString + ';';
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

{ TSafeInTests }

procedure TSafeInTests.Setup;
begin
  FConnection := CreateTestConnection;
  FModel := TBaseModel.Create(FConnection);
  FConnection.Execute('CREATE TABLE SAFE_ITEM (ID INTEGER PRIMARY KEY, NAME TEXT, QTY INTEGER)');
  FConnection.Execute('INSERT INTO SAFE_ITEM (ID, NAME, QTY) VALUES (1, ''red'', 10)');
  FConnection.Execute('INSERT INTO SAFE_ITEM (ID, NAME, QTY) VALUES (2, ''dark, blue'', 20)');
  FConnection.Execute('INSERT INTO SAFE_ITEM (ID, NAME, QTY) VALUES (3, ''O''''Brien'', 30)');
  FConnection.Execute('INSERT INTO SAFE_ITEM (ID, NAME, QTY) VALUES (4, NULL, 40)');
end;

procedure TSafeInTests.TearDown;
begin
  FModel := nil;
  FConnection := nil;
end;

function TSafeInTests.Ids(AQuery: TFDQuery): string;
begin
  Result := '';
  try
    while not AQuery.Eof do
    begin
      Result := Result + AQuery.FieldByName('ID').AsString + ';';
      AQuery.Next;
    end;
  finally
    AQuery.Free;
  end;
end;

// The three places that write IN: Find, the query builder and the cursor.
procedure TSafeInTests.CheckIn(const AColumn: string; const AValue: Variant; const AIds: string);
var
  LCriteria: TList<TCriterion>;
  LBuilder: IQueryBuilder;
begin
  LCriteria := TList<TCriterion>.Create;
  try
    LCriteria.Add(TCriterion.Create(AColumn, coIN, AValue));
    Assert.AreEqual(AIds, Ids(FConnection.Find('SAFE_ITEM', LCriteria)), 'Find');
    Assert.AreEqual(AIds, Ids(FModel.LoadNext(TSafeItem, nil, 10, nil, LCriteria)), 'LoadNext');
  finally
    LCriteria.Free;
  end;

  LBuilder := TQueryBuilder.Create(FModel, TSafeItem);
  Assert.AreEqual(AIds, Ids(LBuilder.Where(AColumn, 'IN', AValue).OrderBy('Id').Execute), 'query builder');
end;

procedure TSafeInTests.Array_FindsTheRows;
begin
  CheckIn('QTY', VarArrayOf([10, 30, 99]), '1;3;');
  CheckIn('NAME', VarArrayOf(['dark, blue', 'O''Brien']), '2;3;');
end;

procedure TSafeInTests.Text_FindsTheRows;
begin
  CheckIn('QTY', '10, 30', '1;3;');
  CheckIn('QTY', 20, '2;');
  CheckIn('QTY', '20', '2;');
  CheckIn('NAME', '''red'',''dark, blue'',''O''''Brien''', '1;2;3;');
  CheckIn('NAME', 'red', '1;');
end;

procedure TSafeInTests.WithoutValues_FindsNothing;
begin
  CheckIn('QTY', '', '');
  CheckIn('QTY', Null, '');
  CheckIn('QTY', VarArrayOf([]), '');
  CheckIn('NAME', VarArrayOf([Null]), '');
end;

procedure TSafeInTests.Injection_IsOnlyAValue;
begin
  CheckIn('NAME', '1) OR (1 = 1', '');
  CheckIn('NAME', 'SELECT NAME FROM SAFE_ITEM', '');
  CheckIn('NAME', VarArrayOf(['''x'') OR (''1'' = ''1''']), '');
end;

procedure TSafeInTests.Find_WithOtherCriteria_KeepsTheParameters;
var
  LCriteria: TList<TCriterion>;
begin
  LCriteria := TList<TCriterion>.Create;
  try
    LCriteria.Add(TCriterion.Create('QTY', coBetween, 15, 45));
    LCriteria.Add(TCriterion.Create('QTY', coIN, '10,20,30'));
    LCriteria.Add(TCriterion.Create('NAME', coLike, 'Brien'));
    LCriteria.Add(TCriterion.Create('ID', 'in', VarArrayOf([2, 3])));
    Assert.AreEqual('3;', Ids(FConnection.Find('SAFE_ITEM', LCriteria)));
  finally
    LCriteria.Free;
  end;
end;

procedure TSafeInTests.QueryBuilder_Group_FindsTheRows;
var
  LBuilder: IQueryBuilder;
begin
  LBuilder := TQueryBuilder.Create(FModel, TSafeItem);
  Assert.AreEqual('1;4;', Ids(
    LBuilder.Where('ID', 'IN', '1,3,4')
      .BeginGroup
        .Where('NAME', 'IN', 'red')
        .Or_.Where('QTY', 'IN', VarArrayOf([20, 40]))
      .EndGroup
      .OrderBy('Id').Execute));
end;

{ TSafeWriteTests }

procedure TSafeWriteTests.Setup;
begin
  FConnection := CreateTestConnection;
  FModel := TBaseModel.Create(FConnection);
  FConnection.Execute('CREATE TABLE SAFE_COMPANY (COMPANY_ID INTEGER, NAME TEXT, DELETED INTEGER)');
  FConnection.Execute('INSERT INTO SAFE_COMPANY VALUES (1, ''a'', 0)');
  FConnection.Execute('INSERT INTO SAFE_COMPANY VALUES (1, ''b'', 0)');
  FConnection.Execute('INSERT INTO SAFE_COMPANY VALUES (2, ''c'', 0)');
end;

procedure TSafeWriteTests.TearDown;
begin
  FModel := nil;
  FConnection := nil;
end;

procedure TSafeWriteTests.CheckRefused(AAction: TTestLocalMethod; const AName: string);
begin
  Assert.WillRaise(AAction, EBridgeConnectionError, AName);
  Assert.AreEqual(ALL_ROWS, Rows(FConnection), AName);
end;

procedure TSafeWriteTests.WithoutId_NoRowChanges;
var
  LItem: TSafeCompanyItem;
begin
  LItem := TSafeCompanyItem.Create;
  try
    LItem.IdCompany := 1;
    LItem.Name := 'z';
    CheckRefused(
      procedure
      begin
        FModel.Update(LItem);
      end, 'update');
    CheckRefused(
      procedure
      begin
        FModel.UpdatePartial(LItem, ['Name']);
      end, 'patch');
    CheckRefused(
      procedure
      begin
        FModel.Delete(LItem);
      end, 'delete');
  finally
    LItem.Free;
  end;
end;

procedure TSafeWriteTests.WithoutId_SoftDeleteAndRestore_NoRowChanges;
var
  LItem: TSafeSoftItem;
begin
  LItem := TSafeSoftItem.Create;
  try
    LItem.IdCompany := 1;
    LItem.Name := 'z';
    CheckRefused(
      procedure
      begin
        FModel.Delete(LItem);
      end, 'soft delete');
    CheckRefused(
      procedure
      begin
        FModel.Restore(LItem);
      end, 'restore');
  finally
    LItem.Free;
  end;
end;

procedure TSafeWriteTests.WithoutId_Batch_NoRowChanges;
var
  LList: TObjectList<TSafeCompanyItem>;
begin
  LList := TObjectList<TSafeCompanyItem>.Create(True);
  try
    LList.Add(TSafeCompanyItem.Create);
    LList[0].IdCompany := 1;
    LList[0].Name := 'z';
    CheckRefused(
      procedure
      begin
        FModel.UpdateBatch(LList, TSafeCompanyItem);
      end, 'update batch');
    CheckRefused(
      procedure
      begin
        FModel.DeleteBatch(LList, TSafeCompanyItem);
      end, 'delete batch');
  finally
    LList.Free;
  end;
end;

procedure TSafeWriteTests.WithoutId_InsertBatchAndRead_Work;
var
  LList: TObjectList<TSafeCompanyItem>;
  LCriteria: TList<TCriterion>;
  LQuery: TFDQuery;
begin
  LCriteria := TList<TCriterion>.Create;
  LList := TObjectList<TSafeCompanyItem>.Create(True);
  try
    LList.Add(TSafeCompanyItem.Create);
    LList[0].IdCompany := 1;
    LList[0].Name := 'z';
    FModel.InsertBatch(LList, TSafeCompanyItem);
    Assert.AreEqual(ALL_ROWS + '1:z:0;', Rows(FConnection));

    LCriteria.Add(TCriterion.Create('COMPANY_ID', coEqual, 1));
    LQuery := FModel.FindAll('SAFE_COMPANY', LCriteria);
    try
      Assert.AreEqual(3, LQuery.RecordCount);
    finally
      LQuery.Free;
    end;
  finally
    LList.Free;
    LCriteria.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TSafeInTests);
  TDUnitX.RegisterTestFixture(TSafeWriteTests);

end.
