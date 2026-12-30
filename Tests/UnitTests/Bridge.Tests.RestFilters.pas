unit Bridge.Tests.RestFilters;

// GET filters over HTTP: the query string may only name mapped properties,
// because the column name goes directly into the SQL.

interface

uses
  DUnitX.TestFramework,
  Horse,
  Bridge.MetaData.Attributes,
  Bridge.Base.Model,
  Bridge.Rest.Controller,
  Bridge.Connection.Interfaces;

type
  [Entity('FILTER_ITEM')]
  TFilterItem = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
    [Column('GROUP_ID')]
    FIdGroup: Integer;
    [Column('UNIT_COST')]
    [ProtectedField('cost.view')]
    FUnitCost: Double;
    [Column('PIN')]
    [JsonIgnore(True, False)]
    FPin: string;
    [Column('TOKEN')]
    FToken: string;
    [Column('NOTE')]
    [JsonIgnore(False, True)]
    FNote: string;
  public
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property IdGroup: Integer read FIdGroup write FIdGroup;
    property UnitCost: Double read FUnitCost write FUnitCost;
    property Pin: string read FPin write FPin;
    [JsonIgnore]
    property Token: string read FToken write FToken;
    property Note: string read FNote write FNote;
  end;

  // Every test runs against both listing routes.
  [TestFixture]
  [Category('Security')]
  TRestFilterTests = class
  private
    function Get(const APath, AQuery: string; out ABody: string): Integer;
    function RowCount(const APath, AQuery: string): Integer;
    procedure CheckRefused(AStatus: Integer; const APath, AName, AValue: string);
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;

    [Test]
    [TestCase('List', '/filter-items')]
    [TestCase('Paged', '/filter-items/paged')]
    procedure MappedNames_Filter(const APath: string);

    [Test]
    [TestCase('List', '/filter-items')]
    [TestCase('Paged', '/filter-items/paged')]
    procedure PaginationNames_AreNotFilters(const APath: string);

    [Test]
    [TestCase('List', '/filter-items')]
    [TestCase('Paged', '/filter-items/paged')]
    procedure UnknownName_IsRefused(const APath: string);

    [Test]
    [TestCase('List', '/filter-items')]
    [TestCase('Paged', '/filter-items/paged')]
    procedure SqlInName_IsRefused(const APath: string);

    [Test]
    [TestCase('List', '/filter-items')]
    [TestCase('Paged', '/filter-items/paged')]
    procedure SqlInValue_IsOnlyData(const APath: string);

    [Test]
    [TestCase('List', '/filter-items')]
    [TestCase('Paged', '/filter-items/paged')]
    procedure ProtectedField_IsForbidden(const APath: string);

    [Test]
    [TestCase('List', '/filter-items')]
    [TestCase('Paged', '/filter-items/paged')]
    procedure JsonIgnoredField_IsRefused(const APath: string);
  end;

implementation

uses
  System.SysUtils,
  System.JSON,
  Bridge.Tests.HttpServer,
  Tests.Shared;

type
  TFilterController = class(TRestController<TFilterItem, TBaseModel>);

var
  GConnection: IConnection;

procedure GetItems(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TFilterController;
begin
  LController := TFilterController.Create(GConnection);
  try
    LController.GetAll(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

procedure GetItemsPaged(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TFilterController;
begin
  LController := TFilterController.Create(GConnection);
  try
    LController.GetAllPaged(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

{ TRestFilterTests }

procedure TRestFilterTests.SetupFixture;
begin
  GConnection := CreateTestConnection;
  // SECRET exists in the table but not in the entity.
  GConnection.Execute('CREATE TABLE FILTER_ITEM (ID INTEGER PRIMARY KEY, NAME TEXT, ' +
    'GROUP_ID INTEGER, UNIT_COST REAL, SECRET TEXT, PIN TEXT, TOKEN TEXT, NOTE TEXT)');
  GConnection.Execute('INSERT INTO FILTER_ITEM VALUES (1, ''one'', 10, 1.5, ''x'', ''p123'', ''t456'', ''n789'')');
  GConnection.Execute('INSERT INTO FILTER_ITEM VALUES (2, ''two'', 10, 2.5, ''x'', ''p123'', ''t456'', ''n789'')');
  GConnection.Execute('INSERT INTO FILTER_ITEM VALUES (3, ''three'', 20, 3.5, ''x'', ''p123'', ''t456'', ''n789'')');
  GConnection.Execute('CREATE TABLE FILTER_USER (PWD TEXT)');
  GConnection.Execute('INSERT INTO FILTER_USER VALUES (''s3cret'')');

  TTestHttpServer.Start;
  THorse.Get('/filter-items', GetItems);
  THorse.Get('/filter-items/paged', GetItemsPaged);
end;

procedure TRestFilterTests.TearDownFixture;
begin
  GConnection := nil;
end;

function TRestFilterTests.Get(const APath, AQuery: string; out ABody: string): Integer;
begin
  Result := TTestHttpServer.Send('GET', APath + '?' + AQuery, '', ABody);
end;

function TRestFilterTests.RowCount(const APath, AQuery: string): Integer;
var
  LStatus: Integer;
  LBody: string;
  LJson: TJSONValue;
  LRows: TJSONValue;
begin
  LStatus := Get(APath, AQuery, LBody);
  Assert.AreEqual(200, LStatus, AQuery + ' -> ' + LBody);

  LJson := TJSONObject.ParseJSONValue(LBody);
  try
    LRows := LJson;
    if LJson is TJSONObject then
      LRows := TJSONObject(LJson).GetValue('data');
    Assert.IsTrue(LRows is TJSONArray, 'no list in ' + LBody);
    Result := TJSONArray(LRows).Count;
  finally
    LJson.Free;
  end;
end;

procedure TRestFilterTests.CheckRefused(AStatus: Integer; const APath, AName, AValue: string);
var
  LStatus: Integer;
  LBody: string;
begin
  LStatus := Get(APath, TTestHttpServer.Encode(AName) + '=' + TTestHttpServer.Encode(AValue), LBody);
  Assert.AreEqual(AStatus, LStatus, AName + ' -> ' + LBody);
  Assert.IsFalse(LBody.Contains('three'), AName + ' returned data');
end;

procedure TRestFilterTests.MappedNames_Filter(const APath: string);
begin
  Assert.AreEqual(1, RowCount(APath, 'name=two'), 'JSON name');
  Assert.AreEqual(1, RowCount(APath, 'Name=two'), 'property name');
  Assert.AreEqual(2, RowCount(APath, 'idGroup=10'), 'JSON name, other column name');
  Assert.AreEqual(2, RowCount(APath, 'GROUP_ID=10'), 'column name');
  Assert.AreEqual(1, RowCount(APath, 'idGroup=10&name=two'), 'two filters');
  Assert.AreEqual(1, RowCount(APath, 'id=3'), 'key');
end;

procedure TRestFilterTests.PaginationNames_AreNotFilters(const APath: string);
begin
  Assert.AreEqual(3, RowCount(APath, 'page_size=10&order_by=Name&order_desc=true&cursor='));
end;

procedure TRestFilterTests.UnknownName_IsRefused(const APath: string);
var
  LBody: string;
begin
  CheckRefused(400, APath, 'color', 'red');
  CheckRefused(400, APath, 'SECRET', 'x');
  Assert.AreEqual(400, Get(APath, 'name', LBody), 'name without =');

  // The name must not come back: it could carry HTML.
  Assert.AreEqual(400, Get(APath, TTestHttpServer.Encode('<script>') + '=1', LBody));
  Assert.IsFalse(LBody.Contains('script'), LBody);
end;

procedure TRestFilterTests.SqlInName_IsRefused(const APath: string);
begin
  // Always true: used to return every row.
  CheckRefused(400, APath, '1 LIKE 1 OR ID', '99');
  // Reads another table one character at a time.
  CheckRefused(400, APath, '(SELECT PWD FROM FILTER_USER) LIKE ''s%'' OR ID', '99');
  // Same column under a name that the field protection does not recognize.
  CheckRefused(400, APath, '(UNIT_COST)', '3.5');
  CheckRefused(400, APath, 'FILTER_ITEM.UNIT_COST', '3.5');
  CheckRefused(400, APath, 'ID; DROP TABLE FILTER_ITEM; --', '1');

  Assert.AreEqual(3, RowCount(APath, 'page_size=10'), 'table is intact');
end;

procedure TRestFilterTests.SqlInValue_IsOnlyData(const APath: string);
begin
  Assert.AreEqual(0, RowCount(APath, 'name=' + TTestHttpServer.Encode('x'' OR 1 LIKE 1 --')));
  Assert.AreEqual(0, RowCount(APath, 'id=' + TTestHttpServer.Encode('1 OR 1')));
end;

procedure TRestFilterTests.ProtectedField_IsForbidden(const APath: string);
begin
  CheckRefused(403, APath, 'unitCost', '3.5');
  CheckRefused(403, APath, 'UNIT_COST', '3.5');
  CheckRefused(403, APath, ' unitCost ', '3.5');
end;

procedure TRestFilterTests.JsonIgnoredField_IsRefused(const APath: string);
begin
  // LIKE '%p1%' used to tell whether the hidden value contains the text.
  CheckRefused(400, APath, 'pin', 'p1');
  CheckRefused(400, APath, 'PIN', 'zzz');
  CheckRefused(400, APath, 'token', 't4');
  CheckRefused(400, APath, ' Token ', 't4');
  // Only the input is ignored: the response shows the value.
  Assert.AreEqual(3, RowCount(APath, 'note=n7'));
end;

initialization
  TDUnitX.RegisterTestFixture(TRestFilterTests);

end.
