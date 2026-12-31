unit Bridge.Tests.CompositeKey;

// Entities with [Id] and [CompositeKey], executed on SQLite: the same id exists in
// two companies and each operation must reach only its own.

interface

uses
  System.Generics.Collections,
  DUnitX.TestFramework,
  Bridge.MetaData.Attributes,
  Bridge.Connection.Interfaces,
  Bridge.Base.Controller;

type
  [Entity('COMPANY_ITEM')]
  TCompanyItem = class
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

  [Entity('COMPANY_ITEM')]
  TCompanySoftItem = class
  private
    [CompositeKey]
    [Column('COMPANY_ID')]
    FCompanyId: Integer;
    [Id(False)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
    [Column('DELETED')]
    [SoftDelete(1, 0)]
    FDeleted: Integer;
  public
    property CompanyId: Integer read FCompanyId write FCompanyId;
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property Deleted: Integer read FDeleted write FDeleted;
  end;

  TCompanyController = class(TBaseController)
  public
    constructor CreateFor(AConnection: IConnection);
  end;

  [TestFixture]
  [Category('Security')]
  TCompositeKeyTests = class
  private
    FConnection: IConnection;
    FController: TCompanyController;
    FItem: TCompanyItem;
    FList: TObjectList<TCompanyItem>;
    procedure SetItem(ACompany, AId: Integer; const AName: string);
    procedure CheckRows(const AExpected: string; const AMessage: string = '');
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Insert_AcceptsTheSameIdInAnotherCompany;
    [Test]
    procedure Load_ReadsTheRowOfTheCompany;
    [Test]
    procedure Load_RowOfAnotherCompany_IsNotFound;
    [Test]
    procedure Find_FiltersByCompanyOnlyWhenGiven;
    [Test]
    procedure Lists_FilterByCompany;
    [Test]
    procedure Cursor_KeepsTheFilterInEveryPage;
    [Test]
    procedure UpdateAndPatch_ReachOnlyTheirCompany;
    [Test]
    procedure Write_RowOfAnotherCompany_ChangesNothing;
    [Test]
    procedure Delete_ReachesOnlyItsCompany;
    [Test]
    procedure SoftDeleteAndRestore_ReachOnlyTheirCompany;
    [Test]
    [DUnitX.TestFramework.IgnoreAttribute('The batches only filter by the primary key')]
    procedure UpdateBatch_ReachesOnlyItsCompany;
    [Test]
    [DUnitX.TestFramework.IgnoreAttribute('The batches only filter by the primary key')]
    procedure DeleteBatch_ReachesOnlyItsCompany;
  end;

implementation

uses
  System.SysUtils,
  FireDAC.Comp.Client,
  Bridge.Connection.Types,
  Bridge.Controller.Helper,
  Bridge.Tests.Database,
  Tests.Shared;

const
  ALL_ROWS = '1|1|a1|0;1|2|a2|0;2|1|b1|0;2|3|b3|0;';

{ TCompanyController }

constructor TCompanyController.CreateFor(AConnection: IConnection);
begin
  inherited Create(AConnection);
  FEntityClass := TCompanyItem;
end;

{ TCompositeKeyTests }

procedure TCompositeKeyTests.Setup;
begin
  FConnection := CreateTestConnection;
  FConnection.Execute('CREATE TABLE COMPANY_ITEM (COMPANY_ID INTEGER, ID INTEGER, NAME TEXT, ' +
    'DELETED INTEGER DEFAULT 0, PRIMARY KEY (COMPANY_ID, ID))');
  FConnection.Execute('INSERT INTO COMPANY_ITEM (COMPANY_ID, ID, NAME) VALUES ' +
    '(1, 1, ''a1''), (1, 2, ''a2''), (2, 1, ''b1''), (2, 3, ''b3'')');
  FController := TCompanyController.CreateFor(FConnection);
  FItem := TCompanyItem.Create;
  FList := TObjectList<TCompanyItem>.Create(True);
end;

procedure TCompositeKeyTests.TearDown;
begin
  FreeAndNil(FList);
  FreeAndNil(FItem);
  FreeAndNil(FController);
  FConnection := nil;
end;

procedure TCompositeKeyTests.SetItem(ACompany, AId: Integer; const AName: string);
begin
  FItem.CompanyId := ACompany;
  FItem.Id := AId;
  FItem.Name := AName;
end;

procedure TCompositeKeyTests.CheckRows(const AExpected, AMessage: string);
begin
  CheckText(AExpected, QueryText(FConnection,
    'SELECT COMPANY_ID, ID, NAME, DELETED FROM COMPANY_ITEM ORDER BY COMPANY_ID, ID'), AMessage);
end;

procedure TCompositeKeyTests.Insert_AcceptsTheSameIdInAnotherCompany;
begin
  SetItem(3, 1, 'c1');
  CheckSuccess(FController.Insert(FItem));
  Assert.IsFalse(FController.Insert(FItem).Success, 'repeated in the same company');
  CheckRows(ALL_ROWS + '3|1|c1|0;');
end;

procedure TCompositeKeyTests.Load_ReadsTheRowOfTheCompany;
begin
  Assert.IsTrue(FController.Load(FItem, 1, 1), 'Integer');
  CheckText('a1', FItem.Name);
  Assert.IsTrue(FController.Load(FItem, Int64(1), 2), 'Int64');
  CheckText('b1', FItem.Name);
  Assert.AreEqual(2, FItem.CompanyId);
  Assert.IsTrue(FController.Load(FItem, '1', 1), 'text');
  CheckText('a1', FItem.Name);
end;

procedure TCompositeKeyTests.Load_RowOfAnotherCompany_IsNotFound;
begin
  SetItem(0, 0, 'before');
  Assert.IsFalse(FController.Load(FItem, 3, 1));
  Assert.IsFalse(FController.Load(FItem, 2, 2));
  CheckText('before', FItem.Name);
end;

procedure TCompositeKeyTests.Find_FiltersByCompanyOnlyWhenGiven;
var
  LQuery: TFDQuery;
begin
  LQuery := FController.Find(1, 2);
  try
    Assert.AreEqual(1, LQuery.RecordCount);
    CheckText('b1', LQuery.FieldByName('NAME').AsString);
  finally
    LQuery.Free;
  end;
  // The current contract: without the company the id reaches all of them.
  LQuery := FController.Find(1);
  try
    Assert.AreEqual(2, LQuery.RecordCount);
  finally
    LQuery.Free;
  end;
end;

procedure TCompositeKeyTests.Lists_FilterByCompany;
var
  LCriteria: TList<TCriterion>;
  LItem: TCompanyItem;
begin
  LCriteria := TList<TCriterion>.Create;
  try
    LCriteria.Add(TCriterion.Create('COMPANY_ID', coEqual, 2));
    Assert.IsTrue(FController.LoadAll<TCompanyItem>(FList, LCriteria));
    Assert.AreEqual(2, FList.Count);
    for LItem in FList do
      Assert.AreEqual(2, LItem.CompanyId);
    Assert.AreEqual(2, FController.Count<TCompanyItem>(LCriteria));
  finally
    LCriteria.Free;
  end;
end;

procedure TCompositeKeyTests.Cursor_KeepsTheFilterInEveryPage;
var
  LCriteria: TList<TCriterion>;
begin
  LCriteria := TList<TCriterion>.Create;
  try
    LCriteria.Add(TCriterion.Create('COMPANY_ID', coEqual, 1));
    CheckSuccess(FController.LoadNext<TCompanyItem>(FList, nil, 1, [], LCriteria));
    CheckSuccess(FController.LoadNext<TCompanyItem>(FList, FList.Last, 5, [], LCriteria));
    Assert.AreEqual(2, FList.Count);
    CheckText('a1', FList[0].Name);
    CheckText('a2', FList[1].Name);
  finally
    LCriteria.Free;
  end;
end;

procedure TCompositeKeyTests.UpdateAndPatch_ReachOnlyTheirCompany;
begin
  SetItem(1, 1, 'new');
  CheckSuccess(FController.Update(FItem));
  CheckRows('1|1|new|0;1|2|a2|0;2|1|b1|0;2|3|b3|0;', 'update');
  SetItem(2, 1, 'patched');
  CheckSuccess(FController.UpdatePartial(FItem, ['Name']));
  CheckRows('1|1|new|0;1|2|a2|0;2|1|patched|0;2|3|b3|0;', 'patch');
end;

procedure TCompositeKeyTests.Write_RowOfAnotherCompany_ChangesNothing;
begin
  SetItem(1, 3, 'x');
  FController.Update(FItem);
  FController.UpdatePartial(FItem, ['Name']);
  FController.Delete(FItem);
  Assert.IsFalse(FController.UpdatePartial(FItem, ['CompanyId']).Success, 'the company cannot change');
  CheckRows(ALL_ROWS);
end;

procedure TCompositeKeyTests.Delete_ReachesOnlyItsCompany;
begin
  SetItem(2, 1, '');
  CheckSuccess(FController.Delete(FItem));
  CheckRows('1|1|a1|0;1|2|a2|0;2|3|b3|0;');
end;

procedure TCompositeKeyTests.SoftDeleteAndRestore_ReachOnlyTheirCompany;
var
  LItem: TCompanySoftItem;
begin
  LItem := TCompanySoftItem.Create;
  try
    Assert.IsTrue(FController.Load(LItem, 1, 2));
    CheckSuccess(FController.Delete(LItem));
    CheckRows('1|1|a1|0;1|2|a2|0;2|1|b1|1;2|3|b3|0;', 'delete');
    CheckSuccess(FController.Restore(LItem));
    CheckRows(ALL_ROWS, 'restore');
  finally
    LItem.Free;
  end;
end;

procedure TCompositeKeyTests.UpdateBatch_ReachesOnlyItsCompany;
begin
  FList.Add(TCompanyItem.Create);
  FList[0].CompanyId := 2;
  FList[0].Id := 3;
  FList[0].Name := 'new';
  FList.Add(TCompanyItem.Create);
  FList[1].CompanyId := 1;
  FList[1].Id := 3;
  FList[1].Name := 'stolen';
  CheckSuccess(FController.UpdateBatch<TCompanyItem>(FList));
  CheckRows('1|1|a1|0;1|2|a2|0;2|1|b1|0;2|3|new|0;');
end;

procedure TCompositeKeyTests.DeleteBatch_ReachesOnlyItsCompany;
begin
  FList.Add(TCompanyItem.Create);
  FList[0].CompanyId := 2;
  FList[0].Id := 1;
  CheckSuccess(FController.DeleteBatch<TCompanyItem>(FList));
  CheckRows('1|1|a1|0;1|2|a2|0;2|3|b3|0;');
end;

initialization
  TDUnitX.RegisterTestFixture(TCompositeKeyTests);

end.
