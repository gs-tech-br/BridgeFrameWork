unit Bridge.Tests.RestPagination;

// page_size, order_by and cursor over HTTP. All three come from the client: a
// refused value gets a 400 (403 for a protected field) and never changes the SQL.

interface

uses
  System.JSON,
  DUnitX.TestFramework,
  Horse,
  Bridge.MetaData.Attributes,
  Bridge.Base.Model,
  Bridge.Rest.Controller,
  Bridge.Connection.Interfaces;

type
  [Entity('PAGE_ITEM')]
  TPageItem = class
  private
    [Id(True)]
    [Column('ID')]
    FId: Integer;
    [Column('NAME')]
    FName: string;
    [Column('GROUP_ID')]
    FIdGroup: Integer;
    [Column('PRICE')]
    FPrice: Double;
    [Column('PIN')]
    [JsonIgnore(True, False)]
    FPin: string;
    [Column('UNIT_COST')]
    [ProtectedField('cost.view')]
    FUnitCost: Double;
  public
    property Id: Integer read FId write FId;
    property Name: string read FName write FName;
    property IdGroup: Integer read FIdGroup write FIdGroup;
    property Price: Double read FPrice write FPrice;
    property Pin: string read FPin write FPin;
    property UnitCost: Double read FUnitCost write FUnitCost;
  end;

  // One field of each type that a cursor can carry. It has no table.
  [Entity('CURSOR_TYPES')]
  TCursorTypes = class
  private
    [Id(False)]
    [Column('ID')]
    FId: Int64;
    [Column('PARENT_ID')]
    [NullIfZero]
    FIdParent: Integer;
    [Column('ACTIVE')]
    FActive: Boolean;
    [Column('AMOUNT')]
    FAmount: Currency;
    [Column('CREATED_AT')]
    FCreatedAt: TDateTime;
    [Column('DUE_DATE')]
    FDueDate: TDate;
    [Column('EXTRA')]
    FExtra: Variant;
  public
    property Id: Int64 read FId write FId;
    property IdParent: Integer read FIdParent write FIdParent;
    property Active: Boolean read FActive write FActive;
    property Amount: Currency read FAmount write FAmount;
    property CreatedAt: TDateTime read FCreatedAt write FCreatedAt;
    property DueDate: TDate read FDueDate write FDueDate;
    property Extra: Variant read FExtra write FExtra;
  end;

  // Every HTTP test runs against both listing routes.
  [TestFixture]
  [Category('Security')]
  TRestPaginationTests = class
  private
    function Get(const APath, AQuery: string; out ABody: string): Integer;
    function GetJson(const APath, AQuery: string): TJSONValue;
    function RowsOf(AJson: TJSONValue): TJSONArray;
    function Ids(const APath, AQuery: string): string;
    function CursorOf(const AJson: string): string;
    procedure CheckRefused(AStatus: Integer; const APath, AQuery, AMessage: string);
    procedure CheckAllPages(const AOrder: string);
  public
    [SetupFixture]
    procedure SetupFixture;
    [TearDownFixture]
    procedure TearDownFixture;
    [TearDown]
    procedure TearDown;

    [Test]
    [TestCase('Text', 'abc')]
    [TestCase('Zero', '0')]
    [TestCase('Negative', '-1')]
    [TestCase('LowestInteger', '-2147483648')]
    [TestCase('Decimal', '1.5')]
    [TestCase('AboveInteger', '99999999999')]
    procedure PageSize_Invalid_UsesDefault(const AValue: string);

    [Test]
    procedure PageSize_Empty_UsesDefault;

    [Test]
    [TestCase('OneAbove', '3')]
    [TestCase('Large', '1000000')]
    [TestCase('LargestInteger', '2147483647')]
    procedure PageSize_AboveMaximum_IsReduced(const AValue: string);

    [Test]
    procedure PageSize_DefaultMaximum_Is1000;
    [Test]
    procedure MaxPageSize_KeepsRoomForTheExtraRow;

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Order_PropertyOrColumn_Sorts(const APath: string);

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Order_UnknownName_IsRefused(const APath: string);

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Order_JsonIgnoredField_IsRefused(const APath: string);

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Order_ProtectedField_IsForbidden(const APath: string);

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Cursor_Malformed_IsRefused(const APath: string);

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Cursor_WrongKey_IsRefused(const APath: string);

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Cursor_OfAnotherOrder_IsRefused(const APath: string);

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Cursor_ExtraFields_AreIgnored(const APath: string);

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Cursor_SqlInValue_IsOnlyData(const APath: string);

    [Test]
    [TestCase('List', '/page-items')]
    [TestCase('Paged', '/page-items/paged')]
    procedure Cursor_WithUnescapedPlus_IsAccepted(const APath: string);

    [Test]
    procedure Cursor_WithWholeRow_IsAccepted;
    [Test]
    procedure Cursor_VisitsEveryRowOnce;
    [Test]
    procedure Cursor_KeepsTheValueOfEachType;
    [Test]
    procedure DecodeCursor_Invalid_StillReturnsNil;
  end;

implementation

uses
  System.SysUtils,
  System.Variants,
  System.DateUtils,
  System.NetEncoding,
  System.Generics.Collections,
  Bridge.Connection.Types,
  Bridge.Horse.Pagination,
  Bridge.Tests.HttpServer,
  Tests.Shared;

type
  TPageController = class(TRestController<TPageItem, TBaseModel>);

var
  GConnection: IConnection;

procedure GetItems(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TPageController;
begin
  LController := TPageController.Create(GConnection);
  try
    LController.GetAll(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

procedure GetItemsPaged(Req: THorseRequest; Res: THorseResponse; Next: TProc);
var
  LController: TPageController;
begin
  LController := TPageController.Create(GConnection);
  try
    LController.GetAllPaged(Req, Res, Next);
  finally
    LController.Free;
  end;
end;

{ TRestPaginationTests }

procedure TRestPaginationTests.SetupFixture;
begin
  GConnection := CreateTestConnection;
  GConnection.Execute('CREATE TABLE PAGE_ITEM (ID INTEGER PRIMARY KEY, NAME TEXT, ' +
    'GROUP_ID INTEGER, PRICE REAL, PIN TEXT, UNIT_COST REAL)');
  GConnection.Execute('INSERT INTO PAGE_ITEM VALUES (1, ''a'', 30, 2.5, ''p5'', 1)');
  GConnection.Execute('INSERT INTO PAGE_ITEM VALUES (2, ''b'', 10, 2.5, ''p4'', 2)');
  GConnection.Execute('INSERT INTO PAGE_ITEM VALUES (3, ''b'', 20, 1.5, ''p3'', 3)');
  GConnection.Execute('INSERT INTO PAGE_ITEM VALUES (4, ''c'', 10, 0.5, ''p2'', 4)');
  GConnection.Execute('INSERT INTO PAGE_ITEM VALUES (5, ''d'', 40, 3.5, ''p1'', 5)');

  TTestHttpServer.Start;
  THorse.Get('/page-items', GetItems);
  THorse.Get('/page-items/paged', GetItemsPaged);
end;

procedure TRestPaginationTests.TearDownFixture;
begin
  GConnection := nil;
end;

procedure TRestPaginationTests.TearDown;
begin
  THorseCursorPagination.MaxPageSize := THorseCursorPagination.DEFAULT_MAX_PAGE_SIZE;
end;

function TRestPaginationTests.Get(const APath, AQuery: string; out ABody: string): Integer;
begin
  Result := TTestHttpServer.Send('GET', APath + '?' + AQuery, '', ABody);
end;

function TRestPaginationTests.GetJson(const APath, AQuery: string): TJSONValue;
var
  LStatus: Integer;
  LBody: string;
begin
  LStatus := Get(APath, AQuery, LBody);
  Assert.AreEqual(200, LStatus, AQuery + ' -> ' + LBody);
  Result := TJSONObject.ParseJSONValue(LBody);
  Assert.IsTrue(Assigned(Result), 'not JSON: ' + LBody);
end;

function TRestPaginationTests.RowsOf(AJson: TJSONValue): TJSONArray;
begin
  if AJson is TJSONObject then
    AJson := TJSONObject(AJson).GetValue('data');
  Assert.IsTrue(AJson is TJSONArray, 'no list in the response');
  Result := TJSONArray(AJson);
end;

function TRestPaginationTests.Ids(const APath, AQuery: string): string;
var
  LJson: TJSONValue;
  LRow: TJSONValue;
begin
  Result := '';
  LJson := GetJson(APath, AQuery);
  try
    for LRow in RowsOf(LJson) do
      Result := Result + TJSONObject(LRow).GetValue('id').Value;
  finally
    LJson.Free;
  end;
end;

function TRestPaginationTests.CursorOf(const AJson: string): string;
begin
  Result := TTestHttpServer.Encode(TNetEncoding.Base64.Encode(AJson));
end;

procedure TRestPaginationTests.CheckRefused(AStatus: Integer; const APath, AQuery,
  AMessage: string);
var
  LStatus: Integer;
  LBody: string;
begin
  LStatus := Get(APath, AQuery, LBody);
  Assert.AreEqual(AStatus, LStatus, AQuery + ' -> ' + LBody);
  Assert.AreEqual(AMessage, LBody, AQuery);
end;

procedure TRestPaginationTests.PageSize_Invalid_UsesDefault(const AValue: string);
var
  LJson: TJSONValue;
begin
  LJson := GetJson('/page-items/paged', 'page_size=' + AValue);
  try
    Assert.AreEqual(20, LJson.GetValue<Integer>('pagination.page_size'));
    Assert.AreEqual(5, RowsOf(LJson).Count);
  finally
    LJson.Free;
  end;
end;

procedure TRestPaginationTests.PageSize_Empty_UsesDefault;
begin
  PageSize_Invalid_UsesDefault('');
end;

procedure TRestPaginationTests.PageSize_AboveMaximum_IsReduced(const AValue: string);
var
  LJson: TJSONValue;
begin
  THorseCursorPagination.MaxPageSize := 2;

  LJson := GetJson('/page-items/paged', 'page_size=' + AValue);
  try
    Assert.AreEqual(2, LJson.GetValue<Integer>('pagination.page_size'));
    Assert.AreEqual(2, RowsOf(LJson).Count);
    Assert.IsTrue(LJson.GetValue<Boolean>('pagination.has_more'), 'has_more');
  finally
    LJson.Free;
  end;

  // The plain list returns the extra row that tells the middleware there is more.
  Assert.AreEqual('123', Ids('/page-items', 'page_size=' + AValue));
end;

procedure TRestPaginationTests.PageSize_DefaultMaximum_Is1000;
var
  LJson: TJSONValue;
begin
  LJson := GetJson('/page-items/paged', 'page_size=2147483647');
  try
    Assert.AreEqual(1000, LJson.GetValue<Integer>('pagination.page_size'));
  finally
    LJson.Free;
  end;
end;

procedure TRestPaginationTests.MaxPageSize_KeepsRoomForTheExtraRow;
begin
  THorseCursorPagination.MaxPageSize := MaxInt;
  Assert.AreEqual(MaxInt - 1, THorseCursorPagination.MaxPageSize);
  Assert.AreEqual('12345', Ids('/page-items', 'page_size=2147483647'));

  THorseCursorPagination.MaxPageSize := 0;
  Assert.AreEqual(1, THorseCursorPagination.MaxPageSize);
end;

procedure TRestPaginationTests.Order_PropertyOrColumn_Sorts(const APath: string);
begin
  Assert.AreEqual('12345', Ids(APath, 'order_by='), 'no order');
  Assert.AreEqual('54231', Ids(APath, 'order_by=Name&order_desc=true'), 'property');
  Assert.AreEqual('24315', Ids(APath, 'order_by=idGroup'), 'JSON name');
  // The column name used to be ignored.
  Assert.AreEqual('24315', Ids(APath, 'order_by=GROUP_ID'), 'column');
end;

procedure TRestPaginationTests.Order_UnknownName_IsRefused(const APath: string);
const
  NAMES: array[0..5] of string = ('Color', 'Id,Name', 'Id DESC', 'PAGE_ITEM.ID',
    '(SELECT 1)', 'ID; DROP TABLE PAGE_ITEM; --');
var
  LName: string;
  LQuery: string;
begin
  for LName in NAMES do
  begin
    LQuery := 'order_by=' + TTestHttpServer.Encode(LName);
    CheckRefused(400, APath, LQuery, 'Unknown order field');
    // Used to be a 500 with the class name.
    CheckRefused(400, APath, LQuery + '&cursor=' + CursorOf('{"id":1}'), 'Unknown order field');
  end;

  Assert.AreEqual('12345', Ids(APath, 'page_size=10'), 'table is intact');
end;

procedure TRestPaginationTests.Order_JsonIgnoredField_IsRefused(const APath: string);
begin
  CheckRefused(400, APath, 'order_by=pin', 'Unknown order field');
  CheckRefused(400, APath, 'order_by=PIN', 'Unknown order field');
  // Moving the value of this cursor used to locate the PIN by bisection.
  CheckRefused(400, APath, 'order_by=pin&cursor=' + CursorOf('{"pin":"p3","id":0}'),
    'Unknown order field');
end;

procedure TRestPaginationTests.Order_ProtectedField_IsForbidden(const APath: string);
var
  LBody: string;
  LCursor: string;
begin
  LCursor := '&cursor=' + CursorOf('{"unitCost":3,"id":0}');
  Assert.AreEqual(403, Get(APath, 'order_by=unitCost', LBody), LBody);
  Assert.AreEqual(403, Get(APath, 'order_by=UNIT_COST', LBody), LBody);
  Assert.AreEqual(403, Get(APath, 'order_by=%20unitCost%20', LBody), LBody);
  Assert.AreEqual(403, Get(APath, 'order_by=unitCost' + LCursor, LBody), LBody);
end;

procedure TRestPaginationTests.Cursor_Malformed_IsRefused(const APath: string);
const
  CONTENTS: array[0..7] of string = ('text', '[]', '[{"id":1}]', '1', 'null', '"id"',
    '{"id":1', '{id:1}');
var
  LContent: string;
begin
  CheckRefused(400, APath, 'cursor=abc', 'Invalid cursor');
  CheckRefused(400, APath, 'cursor=%25%25%25', 'Invalid cursor');
  CheckRefused(400, APath, 'cursor=' + TTestHttpServer.Encode('//79/A=='), 'Invalid cursor');
  CheckRefused(400, APath, 'cursor=' + TTestHttpServer.Encode('{"id":1}'), 'Invalid cursor');
  for LContent in CONTENTS do
    CheckRefused(400, APath, 'cursor=' + CursorOf(LContent), 'Invalid cursor');
end;

procedure TRestPaginationTests.Cursor_WrongKey_IsRefused(const APath: string);
const
  CONTENTS: array[0..9] of string = ('{}', '{"name":"a"}', '{"id":null}', '{"id":"1"}',
    '{"id":"1 OR 1=1"}', '{"id":1.5}', '{"id":99999999999}', '{"id":true}',
    '{"id":[1]}', '{"id":{"id":1}}');
var
  LContent: string;
begin
  for LContent in CONTENTS do
    CheckRefused(400, APath, 'cursor=' + CursorOf(LContent), 'Invalid cursor');
end;

procedure TRestPaginationTests.Cursor_OfAnotherOrder_IsRefused(const APath: string);
begin
  CheckRefused(400, APath, 'order_by=Name&cursor=' + CursorOf('{"id":1}'), 'Invalid cursor');
  CheckRefused(400, APath, 'order_by=Name&cursor=' + CursorOf('{"name":5,"id":1}'), 'Invalid cursor');
  CheckRefused(400, APath, 'order_by=Name&cursor=' + CursorOf('{"name":null,"id":1}'), 'Invalid cursor');
  CheckRefused(400, APath, 'order_by=Price&cursor=' + CursorOf('{"price":"2.5","id":1}'), 'Invalid cursor');
end;

procedure TRestPaginationTests.Cursor_ExtraFields_AreIgnored(const APath: string);
begin
  Assert.AreEqual('45', Ids(APath, 'cursor=' + CursorOf('{"id":3}')));
  Assert.AreEqual('45', Ids(APath, 'cursor=' + CursorOf(
    '{"id":3,"pin":"p1","unitCost":"x","color":{"a":[1]},"1=1 OR ID":1}')));
end;

procedure TRestPaginationTests.Cursor_SqlInValue_IsOnlyData(const APath: string);
begin
  // Sorts after 'a' and before 'b'.
  Assert.AreEqual('2345', Ids(APath, 'order_by=Name&cursor=' +
    CursorOf('{"name":"a'' OR 1=1 --","id":0}')));
end;

procedure TRestPaginationTests.Cursor_WithUnescapedPlus_IsAccepted(const APath: string);
var
  LCursor: string;
begin
  LCursor := TNetEncoding.Base64.Encode('{"id":3,"note":">>>>>>"}');
  Assert.IsTrue(LCursor.Contains('+'), LCursor);
  Assert.AreEqual('45', Ids(APath, 'cursor=' + TTestHttpServer.Encode(LCursor.Replace('+', ' '))));
end;

procedure TRestPaginationTests.Cursor_WithWholeRow_IsAccepted;
var
  LJson: TJSONValue;
  LCursor: string;
begin
  // The CursorPagination middleware writes the whole last row in the cursor.
  LJson := GetJson('/page-items', 'order_by=Name');
  try
    LCursor := CursorOf(RowsOf(LJson).Items[1].ToJSON);
  finally
    LJson.Free;
  end;
  Assert.AreEqual('345', Ids('/page-items', 'order_by=Name&cursor=' + LCursor));
end;

procedure TRestPaginationTests.CheckAllPages(const AOrder: string);
var
  LJson: TJSONValue;
  LRow: TJSONValue;
  LCursor: string;
  LIds: string;
  LId: string;
  LPages: Integer;
begin
  LIds := '';
  LCursor := '';
  LPages := 0;
  repeat
    LJson := GetJson('/page-items/paged', 'page_size=2&' + AOrder + '&cursor=' +
      TTestHttpServer.Encode(LCursor));
    try
      for LRow in RowsOf(LJson) do
      begin
        LId := TJSONObject(LRow).GetValue('id').Value;
        Assert.IsFalse(LIds.Contains(LId), AOrder + ': repeated id ' + LId + ' after ' + LIds);
        LIds := LIds + LId;
      end;
      LCursor := '';
      if LJson.GetValue<Boolean>('pagination.has_more') then
        LCursor := LJson.GetValue<string>('pagination.next_cursor');
    finally
      LJson.Free;
    end;
    Inc(LPages);
  until LCursor.IsEmpty or (LPages > 5);

  Assert.AreEqual(5, LIds.Length, AOrder + ': ' + LIds);
  Assert.AreEqual(3, LPages, AOrder + ': pages');
end;

procedure TRestPaginationTests.Cursor_VisitsEveryRowOnce;
begin
  CheckAllPages('order_by=');
  CheckAllPages('order_by=Id&order_desc=true');
  CheckAllPages('order_by=Name');
  CheckAllPages('order_by=Name&order_desc=true');
  CheckAllPages('order_by=Price');
  CheckAllPages('order_by=idGroup');
  // The column name with a cursor used to be a 500.
  CheckAllPages('order_by=GROUP_ID');
end;

procedure TRestPaginationTests.Cursor_KeepsTheValueOfEachType;
const
  FIELDS: array[0..5] of string = ('IdParent', 'Active', 'Amount', 'CreatedAt', 'DueDate', 'Extra');
var
  LItem: TCursorTypes;
  LRead: TCursorTypes;
  LOrder: TArray<TOrderByItem>;
  LField: string;

  procedure Load(const AContext: string);
  begin
    FreeAndNil(LRead);
    Assert.IsTrue(THorseCursorPagination.TryDecodeCursor<TCursorTypes>(
      THorseCursorPagination.EncodeCursor(LItem, LOrder), LOrder, LRead), AContext);
  end;

begin
  LOrder := [];
  for LField in FIELDS do
    LOrder := LOrder + [TOrderByItem.Create(LField)];

  LRead := nil;
  LItem := TCursorTypes.Create;
  try
    LItem.Id := 5000000001;
    LItem.Extra := Null;
    Load('zero values');
    Assert.IsTrue(LRead.Id = LItem.Id, 'Id');
    Assert.AreEqual(0, LRead.IdParent, 'IdParent');
    Assert.IsTrue(LRead.CreatedAt = 0, 'CreatedAt');
    Assert.IsTrue(VarIsNull(LRead.Extra), 'Extra');

    LItem.IdParent := 7;
    LItem.Active := True;
    LItem.Amount := 1234.56;
    LItem.CreatedAt := EncodeDateTime(2026, 2, 3, 4, 5, 6, 0);
    LItem.DueDate := EncodeDate(2026, 7, 8);
    LItem.Extra := 'text';
    Load('filled values');
    Assert.AreEqual(7, LRead.IdParent, 'IdParent');
    Assert.IsTrue(LRead.Active, 'Active');
    Assert.IsTrue(LRead.Amount = LItem.Amount, 'Amount');
    Assert.IsTrue(SameDateTime(LRead.CreatedAt, LItem.CreatedAt), 'CreatedAt');
    Assert.IsTrue(SameDate(LRead.DueDate, LItem.DueDate), 'DueDate');
    Assert.IsTrue(VarToStr(LRead.Extra) = 'text', 'Extra');
  finally
    LItem.Free;
    LRead.Free;
  end;
end;

procedure TRestPaginationTests.DecodeCursor_Invalid_StillReturnsNil;
begin
  // Controllers that call it directly keep restarting from the first page.
  Assert.IsTrue(THorseCursorPagination.DecodeCursor<TPageItem>('') = nil, 'empty');
  Assert.IsTrue(THorseCursorPagination.DecodeCursor<TPageItem>('abc') = nil, 'not Base64');
  Assert.IsTrue(THorseCursorPagination.DecodeCursor<TPageItem>(
    TNetEncoding.Base64.Encode('[1]')) = nil, 'not an object');
end;

initialization
  TDUnitX.RegisterTestFixture(TRestPaginationTests);

end.
