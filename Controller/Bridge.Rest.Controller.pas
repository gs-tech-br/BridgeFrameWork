unit Bridge.Rest.Controller;

interface

uses
  System.Classes,
  System.SysUtils,
  System.JSON,
  System.Rtti,
  System.Generics.Collections,
  Data.DB,
  Horse,
  Bridge.Connection.Interfaces,
  Bridge.Connection.Types,
  Bridge.Connection.Pool,
  Bridge.Neon.Config,
  Bridge.MetaData.Attributes,
  Bridge.MetaData.Types,
  Bridge.MetaData.Manager,
  Bridge.MetaData.Validation.Helper,
  Bridge.Base.Model,
  Bridge.Controller.Interfaces,
  Bridge.Base.Controller,
  Bridge.Controller.Errors,
  Bridge.Horse.Pagination,
  Bridge.ResponseProtection;

type
  TBaseModelClass = class of TBaseModel;

  /// <summary>
  /// Base REST Controller class.
  /// </summary>
  TRestController = class(TBaseController)
  private
    class function IsInternalError(E: Exception): Boolean; static;
    class procedure LogError(E: Exception; const AContext: string); static;
    function RefusedOperation(E: Exception): TValidate;
    function TryFindVisibleProperty(AEntityClass: TClass; const AName: string;
      out APropMeta: TPropertyMeta): Boolean;
  public
    // An exception raised by a hook that runs outside the validation of the base
    // class (SetDefaultFields, allowsInsert...) becomes a refused operation.
    function Insert(Sender: TObject): TValidate; override;
    function Update(Sender: TObject): TValidate; override;
    function UpdatePartial(Sender: TObject; const AFieldsToUpdate: TArray<string>): TValidate; override;
    function Delete(Sender: TObject): TValidate; override;

    procedure Get(Req: THorseRequest; Res: THorseResponse; Next: TProc); virtual;
    procedure GetAll(Req: THorseRequest; Res: THorseResponse; Next: TProc); virtual;
    procedure GetAllPaged(Req: THorseRequest; Res: THorseResponse; Next: TProc); virtual;
    procedure Post(Req: THorseRequest; Res: THorseResponse; Next: TProc); virtual;
    procedure Put(Req: THorseRequest; Res: THorseResponse; Next: TProc); virtual;
    procedure Patch(Req: THorseRequest; Res: THorseResponse; Next: TProc); virtual;
    procedure Del(Req: THorseRequest; Res: THorseResponse; Next: TProc); overload; virtual;
    procedure RegisterRoutes(App: THorse; const BasePath: string); virtual;

  protected
    /// <summary>
    /// Runs the action and answers for its exceptions. EHorseException is meant for
    /// the client and keeps its status and text; any other exception is logged and
    /// the client only receives a generic 500.
    /// </summary>
    procedure SafeExecute(Res: THorseResponse; AAction: TProc); virtual;

    /// <summary>
    /// Database and framework errors are logged and replaced by a generic text;
    /// the message of any other exception is a business rule and goes to the client.
    /// </summary>
    function FailureMessage(E: Exception): string; override;

    /// <summary>
    /// Takes a connection from the pool. On failure logs the error, answers a
    /// generic 500 and returns False.
    /// </summary>
    class function TryAcquireConnection(Res: THorseResponse; const AContext: string;
      out AConnection: IConnection): Boolean; static;

    /// <summary>
    /// Reads page_size, cursor and order_by. order_by must name a mapped property
    /// that the response shows. Returns False when it is refused; the response is
    /// already filled.
    /// </summary>
    function ReadPagination(AEntityClass: TClass; Req: THorseRequest; Res: THorseResponse;
      out AParams: THorsePaginationParams): Boolean;

    /// <summary>
    /// Turns the query string into criteria. Only mapped properties are accepted,
    /// because the column name is written directly into the SQL. Properties that
    /// [JsonIgnore] keeps out of the response are treated as unknown.
    /// Returns False when a filter is refused; the response is already filled.
    /// </summary>
    function AddQueryFilters(AEntityClass: TClass; Req: THorseRequest; Res: THorseResponse;
      ACriteria: TList<TCriterion>): Boolean;
  end;

  /// <summary>
  /// Generic REST Controller with auto JSON support.
  /// </summary>
  TRestController<T: class, constructor; TModel: TBaseModel, constructor> = class(TRestController)
  public
    constructor Create; override;
    constructor Create(AConnection: IConnection); override;

    procedure Get(Req: THorseRequest; Res: THorseResponse; Next: TProc); override;
    procedure GetAll(Req: THorseRequest; Res: THorseResponse; Next: TProc); override;
    procedure GetAllPaged(Req: THorseRequest; Res: THorseResponse; Next: TProc); override;
    procedure Post(Req: THorseRequest; Res: THorseResponse; Next: TProc); override;
    procedure Put(Req: THorseRequest; Res: THorseResponse; Next: TProc); override;
    procedure Patch(Req: THorseRequest; Res: THorseResponse; Next: TProc); override;
    procedure Del(Req: THorseRequest; Res: THorseResponse; Next: TProc); overload; override;
    procedure RegisterRoutes(App: THorse; const BasePath: string); override;
  end;

implementation

uses
  Bridge.Connection.Log.Manager,
  Bridge.MetaData.Consts,
  Bridge.Model.Errors;

{ TRestController }

class function TRestController.IsInternalError(E: Exception): Boolean;
begin
  Result := (E is EDatabaseError) or (E is EExternal) or
    (E is EBridgeConnectionError) or (E is EBridgeMetaDataError) or
    (E is EBridgeModelError) or (E is EBridgeControllerError);
end;

class procedure TRestController.LogError(E: Exception; const AContext: string);
var
  LText: string;
begin
  LText := E.ClassName + ': ' + E.Message;
  if TLogManager.GetInstance.LogProvider.IsEnabled then
    TLogManager.GetInstance.WriteLogError(LText, AContext)
  else if IsConsole then
  begin
    // Without a log provider the detail would be lost.
    try
      Writeln(ErrOutput, '[ERRO] ' + AContext + ' - ' + LText);
    except
      // No standard error stream; the request must still be answered.
    end;
  end;
end;

function TRestController.FailureMessage(E: Exception): string;
begin
  if not IsInternalError(E) then
    Exit(inherited FailureMessage(E));

  LogError(E, Self.ClassName);
  Result := SControllerOperationFailed;
end;

function TRestController.RefusedOperation(E: Exception): TValidate;
begin
  Result.Success := False;
  Result.Message := Self.FailureMessage(E);
end;

function TRestController.Insert(Sender: TObject): TValidate;
begin
  try
    Result := inherited Insert(Sender);
  except
    on E: Exception do
    begin
      if IsInternalError(E) then
        raise;
      Result := RefusedOperation(E);
    end;
  end;
end;

function TRestController.Update(Sender: TObject): TValidate;
begin
  try
    Result := inherited Update(Sender);
  except
    on E: Exception do
    begin
      if IsInternalError(E) then
        raise;
      Result := RefusedOperation(E);
    end;
  end;
end;

function TRestController.UpdatePartial(Sender: TObject;
  const AFieldsToUpdate: TArray<string>): TValidate;
begin
  try
    Result := inherited UpdatePartial(Sender, AFieldsToUpdate);
  except
    on E: Exception do
    begin
      if IsInternalError(E) then
        raise;
      Result := RefusedOperation(E);
    end;
  end;
end;

function TRestController.Delete(Sender: TObject): TValidate;
begin
  try
    Result := inherited Delete(Sender);
  except
    on E: Exception do
    begin
      if IsInternalError(E) then
        raise;
      Result := RefusedOperation(E);
    end;
  end;
end;

class function TRestController.TryAcquireConnection(Res: THorseResponse;
  const AContext: string; out AConnection: IConnection): Boolean;
begin
  AConnection := nil;
  try
    AConnection := TConnectionPool.GetInstance.AcquireConnection;
    Result := True;
  except
    on E: Exception do
    begin
      LogError(E, AContext);
      Res.Status(THTTPStatus.InternalServerError).Send(SControllerInternalError);
      Result := False;
    end;
  end;
end;

procedure TRestController.Get(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  if Assigned(Next) then Next;
end;

procedure TRestController.GetAll(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  if Assigned(Next) then Next;
end;

procedure TRestController.GetAllPaged(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  if Assigned(Next) then Next;
end;

procedure TRestController.Post(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  if Assigned(Next) then Next;
end;

procedure TRestController.Put(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  if Assigned(Next) then Next;
end;

procedure TRestController.Patch(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  if Assigned(Next) then Next;
end;

procedure TRestController.Del(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  if Assigned(Next) then Next;
end;

procedure TRestController.SafeExecute(Res: THorseResponse; AAction: TProc);
begin
  try
    AAction();
  except
    on E: EHorseCallbackInterrupted do
      raise;
    on E: EHorseException do
      Res.Status(E.Status).Send(E.Error);
    on E: Exception do
    begin
      LogError(E, Self.ClassName);
      Res.Status(THTTPStatus.InternalServerError).Send(SControllerInternalError);
    end;
  end;
end;

function TRestController.TryFindVisibleProperty(AEntityClass: TClass; const AName: string;
  out APropMeta: TPropertyMeta): Boolean;
begin
  Result := TMetaDataManager.Instance.TryFindProperty(AEntityClass, AName, APropMeta) and
    TBridgeNeon.IsFieldSerialized(AEntityClass, APropMeta.RttiField);
end;

function TRestController.ReadPagination(AEntityClass: TClass; Req: THorseRequest;
  Res: THorseResponse; out AParams: THorsePaginationParams): Boolean;
var
  LPropMeta: TPropertyMeta;
begin
  Result := False;
  AParams := THorseCursorPagination.ParseParams(Req, 20); // Default 20

  AParams.OrderBy := AParams.OrderBy.Trim;
  if not AParams.OrderBy.IsEmpty then
  begin
    // The name is not echoed, for the same reasons as in AddQueryFilters.
    if not TryFindVisibleProperty(AEntityClass, AParams.OrderBy, LPropMeta) then
    begin
      Res.Status(THTTPStatus.BadRequest).Send(SControllerUnknownOrder);
      Exit;
    end;

    if not TBridgeResponseProtectionManager.CanAccessProperty(AEntityClass, LPropMeta.ColumnName) then
    begin
      Res.Status(THTTPStatus.Forbidden).Send('Forbidden order field: ' + AParams.OrderBy);
      Exit;
    end;

    // The SQL generator only knows property names, and order_by accepts columns too.
    AParams.OrderBy := LPropMeta.RttiField.Name.Substring(1);
  end;

  Result := True;
end;

function TRestController.AddQueryFilters(AEntityClass: TClass; Req: THorseRequest;
  Res: THorseResponse; ACriteria: TList<TCriterion>): Boolean;
var
  LPair: TPair<string, string>;
  LName, LVal: string;
  LPropMeta: TPropertyMeta;
begin
  Result := False;

  for LPair in Req.Query.Dictionary do
  begin
    LName := LPair.Key.Trim;
    if SameText(LName, 'page_size') or SameText(LName, 'cursor') or
       SameText(LName, 'order_by') or SameText(LName, 'order_desc') then
      Continue;

    // The name is not echoed: it is untrusted and the response is not JSON.
    if not TryFindVisibleProperty(AEntityClass, LName, LPropMeta) then
    begin
      Res.Status(THTTPStatus.BadRequest).Send('Unknown filter field');
      Exit;
    end;

    if not TBridgeResponseProtectionManager.CanAccessProperty(AEntityClass, LPropMeta.ColumnName) then
    begin
      Res.Status(THTTPStatus.Forbidden).Send('Forbidden filter field: ' + LName);
      Exit;
    end;

    LVal := LPair.Value;

    // Remove wrapping quotes if present
    if (LVal.Length >= 2) and (LVal.StartsWith('''')) and (LVal.EndsWith('''')) then
      LVal := LVal.Substring(1, LVal.Length - 2)
    else if (LVal.Length >= 2) and (LVal.StartsWith('"')) and (LVal.EndsWith('"')) then
      LVal := LVal.Substring(1, LVal.Length - 2);

    case LPropMeta.TypeKind of
      tkInteger, tkInt64:
        ACriteria.Add(TCriterion.Create(LPropMeta.ColumnName, '=', StrToIntDef(LVal, 0)));
      tkString, tkLString, tkWString, tkUString:
        ACriteria.Add(TCriterion.Create(LPropMeta.ColumnName, 'LIKE', '%' + LVal + '%'));
    else
      ACriteria.Add(TCriterion.Create(LPropMeta.ColumnName, '=', LVal));
    end;
  end;

  Result := True;
end;

procedure TRestController.RegisterRoutes(App: THorse; const BasePath: string);
begin
  App.Get('/' + BasePath, GetAll);
  App.Get('/' + BasePath + '/paged', GetAllPaged);
  App.Get('/' + BasePath + '/:id', Get);
  App.Post('/' + BasePath, Post);
  App.Put('/' + BasePath + '/:id', Put);
  App.Patch('/' + BasePath + '/:id', Patch);
  App.Delete('/' + BasePath + '/:id', Del);
end;

{ TRestController<T, TModel> }

constructor TRestController<T, TModel>.Create;
begin
  inherited Create; 
  // Base creates TBaseModel. We overwrite with TModel.
  FModel := TModel.Create;
end;

constructor TRestController<T, TModel>.Create(AConnection: IConnection);
begin
  inherited Create(AConnection);
  // Base creates TBaseModel. We overwrite with TModel.
  // Using TBaseModelClass cast to helper access the virtual constructor
  FModel := TBaseModelClass(TModel).Create(AConnection);
end;

procedure TRestController<T, TModel>.RegisterRoutes(App: THorse; const BasePath: string);
type
  TBaseCtrlClass = class of TBaseController;
var
  LCtrlClass: TBaseCtrlClass;
  LPathId, LPathPaged, LPath: string;
begin
  LCtrlClass := TBaseCtrlClass(Self.ClassType);
  LPath := '/' + BasePath;
  LPathPaged := '/' + BasePath + '/paged';
  LPathId := '/' + BasePath + '/:id';

  App.Get(LPath, 
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TProc)
    var
      LConn: IConnection;
      LCtrl: TRestController<T, TModel>;
    begin
      if not TRestController.TryAcquireConnection(Res, LCtrlClass.ClassName, LConn) then
        Exit;

      LCtrl := nil;
      try
        LCtrl := LCtrlClass.Create(LConn) as TRestController<T, TModel>;
        LCtrl.GetAll(Req, Res, Next);
      finally
        LCtrl.Free;
        TConnectionPool.GetInstance.ReleaseConnection(LConn);
      end;
    end);

  App.Get(LPathPaged, 
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TProc)
    var
      LConn: IConnection;
      LCtrl: TRestController<T, TModel>;
    begin
      if not TRestController.TryAcquireConnection(Res, LCtrlClass.ClassName, LConn) then
        Exit;

      LCtrl := nil;
      try
        LCtrl := LCtrlClass.Create(LConn) as TRestController<T, TModel>;
        LCtrl.GetAllPaged(Req, Res, Next);
      finally
        LCtrl.Free;
        TConnectionPool.GetInstance.ReleaseConnection(LConn);
      end;
    end);

  App.Get(LPathId, 
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TProc)
    var
      LConn: IConnection;
      LCtrl: TRestController<T, TModel>;
    begin
      if not TRestController.TryAcquireConnection(Res, LCtrlClass.ClassName, LConn) then
        Exit;

      LCtrl := nil;
      try
        LCtrl := LCtrlClass.Create(LConn) as TRestController<T, TModel>;
        LCtrl.Get(Req, Res, Next);
      finally
        LCtrl.Free;
        TConnectionPool.GetInstance.ReleaseConnection(LConn);
      end;
    end);

  App.Post(LPath, 
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TProc)
    var
      LConn: IConnection;
      LCtrl: TRestController<T, TModel>;
    begin
      if not TRestController.TryAcquireConnection(Res, LCtrlClass.ClassName, LConn) then
        Exit;

      LCtrl := nil;
      try
        LCtrl := LCtrlClass.Create(LConn) as TRestController<T, TModel>;
        LCtrl.Post(Req, Res, Next);
      finally
        LCtrl.Free;
        TConnectionPool.GetInstance.ReleaseConnection(LConn);
      end;
    end);

  App.Put(LPathId, 
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TProc)
    var
      LConn: IConnection;
      LCtrl: TRestController<T, TModel>;
    begin
      if not TRestController.TryAcquireConnection(Res, LCtrlClass.ClassName, LConn) then
        Exit;

      LCtrl := nil;
      try
        LCtrl := LCtrlClass.Create(LConn) as TRestController<T, TModel>;
        LCtrl.Put(Req, Res, Next);
      finally
        LCtrl.Free;
        TConnectionPool.GetInstance.ReleaseConnection(LConn);
      end;
    end);

  App.Patch(LPathId, 
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TProc)
    var
      LConn: IConnection;
      LCtrl: TRestController<T, TModel>;
    begin
      if not TRestController.TryAcquireConnection(Res, LCtrlClass.ClassName, LConn) then
        Exit;

      LCtrl := nil;
      try
        LCtrl := LCtrlClass.Create(LConn) as TRestController<T, TModel>;
        LCtrl.Patch(Req, Res, Next);
      finally
        LCtrl.Free;
        TConnectionPool.GetInstance.ReleaseConnection(LConn);
      end;
    end);

  App.Delete(LPathId, 
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TProc)
    var
      LConn: IConnection;
      LCtrl: TRestController<T, TModel>;
    begin
      if not TRestController.TryAcquireConnection(Res, LCtrlClass.ClassName, LConn) then
        Exit;

      LCtrl := nil;
      try
        LCtrl := LCtrlClass.Create(LConn) as TRestController<T, TModel>;
        LCtrl.Del(Req, Res, Next);
      finally
        LCtrl.Free;
        TConnectionPool.GetInstance.ReleaseConnection(LConn);
      end;
    end);
end;

procedure TRestController<T, TModel>.Get(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  SafeExecute(Res, procedure
    var
      LId: string;
      LEntity: T;
      LJsonObj: TJSONObject;
    begin
      LId := Req.Params['id'];
      LEntity := T.Create;
      try
        if Self.Load(TObject(LEntity), LId) then
        begin
          LJsonObj := TBridgeNeon.ObjectToJSONObject(TObject(LEntity));
          try
            Res.Send<TJSONObject>(LJsonObj);
          except
            LJsonObj.Free;
            raise;
          end;
        end
        else
          Res.Status(THTTPStatus.NotFound);
      finally
        LEntity.Free;
      end;
    end);
end;

procedure TRestController<T, TModel>.GetAll(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  SafeExecute(Res, procedure
    var
      LList: TObjectList<T>;
      LCriteria: TList<TCriterion>;
      LParams: THorsePaginationParams;
      LLastItem: T;
      LJsonValue: TJSONValue;
    begin
      LList := TObjectList<T>.Create;
      LCriteria := TList<TCriterion>.Create;
      LLastItem := nil;
      try
        if not Self.AddQueryFilters(T, Req, Res, LCriteria) then
          Exit;

        if not Self.ReadPagination(T, Req, Res, LParams) then
          Exit;

        if not THorseCursorPagination.TryDecodeCursor<T>(LParams.CursorStr,
             LParams.GetOrderByItems, LLastItem) then
        begin
          Res.Status(THTTPStatus.BadRequest).Send(SControllerInvalidCursor);
          Exit;
        end;

        // Request one extra item to check if there are more pages
        if Self.LoadNext<T>(LList, TObject(LLastItem), LParams.PageSize + 1, LParams.GetOrderByItems, LCriteria) then
        begin
          LJsonValue := TBridgeNeon.ListToJSONArray<T>(LList);
          Res.Send<TJSONArray>(TJSONArray(LJsonValue));
        end
        else
          Res.Send<TJSONArray>(TJSONArray.Create);
      finally
        if Assigned(LLastItem) then LLastItem.Free;
        LCriteria.Free;
        LList.Free;
      end;
    end);
end;

procedure TRestController<T, TModel>.GetAllPaged(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  SafeExecute(Res, procedure
    var
      LList: TObjectList<T>;
      LCriteria: TList<TCriterion>;
      LParams: THorsePaginationParams;
      LLastItem: T;
      LNextCursor: string;
      LHasMore: Boolean;
    begin
      LList := TObjectList<T>.Create;
      LCriteria := TList<TCriterion>.Create;
      LLastItem := nil;
      try
        if not Self.AddQueryFilters(T, Req, Res, LCriteria) then
          Exit;

        if not Self.ReadPagination(T, Req, Res, LParams) then
          Exit;

        if not THorseCursorPagination.TryDecodeCursor<T>(LParams.CursorStr,
             LParams.GetOrderByItems, LLastItem) then
        begin
          Res.Status(THTTPStatus.BadRequest).Send(SControllerInvalidCursor);
          Exit;
        end;

        // Request one extra item to check if there are more pages
        if Self.LoadNext<T>(LList, TObject(LLastItem), LParams.PageSize + 1, LParams.GetOrderByItems, LCriteria) then
        begin
          LHasMore := LList.Count > LParams.PageSize;
          
          if LHasMore then
            LList.Delete(LList.Count - 1); // Remove the extra item
            
          if LList.Count > 0 then
            LNextCursor := THorseCursorPagination.EncodeCursor(TObject(LList.Last), LParams.GetOrderByItems)
          else
            LNextCursor := '';
            
          Res.Send<TJSONObject>(THorseCursorPagination.BuildResponse<T>(LList, LNextCursor, LParams.PageSize, LHasMore));
        end
        else
        begin
          // Empty result
          Res.Send<TJSONObject>(THorseCursorPagination.BuildResponse<T>(LList, '', LParams.PageSize, False));
        end;
      finally
        if Assigned(LLastItem) then LLastItem.Free;
        LCriteria.Free;
        LList.Free;
      end;
    end);
end;

procedure TRestController<T, TModel>.Patch(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  SafeExecute(Res, procedure
    var
      LEntity: T;
      LBody: TJSONObject;
      LId: string;
      LValidate: TValidate;
      LResponseJson: TJSONObject;
      LFieldsToUpdate: TArray<string>;
      LPair: TJSONPair;
      I: Integer;
    begin
      LId := Req.Params['id'];

      try
        LBody := Req.Body<TJSONObject>;
      except
        Res.Status(THTTPStatus.BadRequest).Send('Invalid JSON Body');
        Exit;
      end;

      if not Assigned(LBody) then
      begin
        Res.Status(THTTPStatus.BadRequest).Send('JSON Body required');
        Exit;
      end;

      LEntity := T.Create;
      try
        // Load existing entity from database
        if not Self.Load(TObject(LEntity), LId) then
        begin
          Res.Status(THTTPStatus.NotFound);
          Exit;
        end;

        // Extract field names from JSON body
        SetLength(LFieldsToUpdate, LBody.Count);
        I := 0;
        for LPair in LBody do
        begin
          LFieldsToUpdate[I] := LPair.JsonString.Value;
          Inc(I);
        end;

        // Apply only the fields present in JSON to the loaded entity
        TBridgeNeon.JSONToObject(TObject(LEntity), LBody);

        // Update only the specified fields in the database
        LValidate := Self.UpdatePartial(TObject(LEntity), LFieldsToUpdate);

        if LValidate.Success then
        begin
          LResponseJson := TBridgeNeon.ObjectToJSONObject(TObject(LEntity));
          try
            Res.Status(THTTPStatus.OK).Send<TJSONObject>(LResponseJson);
          except
             LResponseJson.Free;
             raise;
          end;
        end
        else
          Res.Status(THTTPStatus.BadRequest).Send(LValidate.Message);
      finally
        LEntity.Free;
      end;
    end);
end;

procedure TRestController<T, TModel>.Post(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  SafeExecute(Res, procedure
    var
      LEntity: T;
      LBody: TJSONObject;
      LValidate: TValidate;
      LResponseJson: TJSONObject;
    begin
      try
        LBody := Req.Body<TJSONObject>;
      except
        Res.Status(THTTPStatus.BadRequest).Send('Invalid JSON Body');
        Exit;
      end;

      if not Assigned(LBody) then
      begin
        Res.Status(THTTPStatus.BadRequest).Send('JSON Body required');
        Exit;
      end;

      LEntity := T.Create;
      try
        TBridgeNeon.JSONToObject(TObject(LEntity), LBody);
        
        LValidate := Self.Insert(TObject(LEntity));
        
        if LValidate.Success then
        begin
          LResponseJson := TBridgeNeon.ObjectToJSONObject(TObject(LEntity));
          try
            Res.Status(THTTPStatus.Created).Send<TJSONObject>(LResponseJson);
          except
            LResponseJson.Free;
            raise;
          end;
        end
        else
          Res.Status(THTTPStatus.BadRequest).Send(LValidate.Message);
      finally
        LEntity.Free;
      end;
    end);
end;

procedure TRestController<T, TModel>.Put(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  SafeExecute(Res, procedure
    var
      LEntity: T;
      LExisting: T;
      LKeyField: TRttiField;
      LKeyValue: TValue;
      LBodyId: TJSONValue;
      LBody: TJSONObject;
      LId: string;
      LValidate: TValidate;
      LResponseJson: TJSONObject;
    begin
      LId := Req.Params['id'];

      try
        LBody := Req.Body<TJSONObject>;
      except
        Res.Status(THTTPStatus.BadRequest).Send('Invalid JSON Body');
        Exit;
      end;

      if not Assigned(LBody) then
      begin
        Res.Status(THTTPStatus.BadRequest).Send('JSON Body required');
        Exit;
      end;

      LExisting := nil;
      LEntity := T.Create;
      try
        // The URL chooses the record; the body only carries the new values.
        LExisting := T.Create;
        if not Self.Load(TObject(LExisting), LId) then
        begin
          Res.Status(THTTPStatus.NotFound);
          Exit;
        end;

        LKeyField := TMetaDataManager.Instance.GetPrimaryKeyField(TObject(LEntity));
        if Assigned(LKeyField) then
        begin
          LKeyValue := LKeyField.GetValue(TObject(LExisting));
          LBodyId := LBody.GetValue(TBridgeNeon.FieldToJSONName(LKeyField.Name));
          if Assigned(LBodyId) and not (LBodyId is TJSONNull) and
             (LBodyId.Value <> LId) and (LBodyId.Value <> LKeyValue.ToString) then
          begin
            Res.Status(THTTPStatus.BadRequest).Send('Body id does not match URL id');
            Exit;
          end;
        end;

        TBridgeNeon.JSONToObject(TObject(LEntity), LBody);

        if Assigned(LKeyField) then
          LKeyField.SetValue(TObject(LEntity), LKeyValue);

        LValidate := Self.Update(TObject(LEntity));
        
        if LValidate.Success then
        begin
          LResponseJson := TBridgeNeon.ObjectToJSONObject(TObject(LEntity));
          try
            Res.Status(THTTPStatus.OK).Send<TJSONObject>(LResponseJson);
          except
             LResponseJson.Free;
             raise;
          end;
        end
        else
          Res.Status(THTTPStatus.BadRequest).Send(LValidate.Message);
      finally
        LExisting.Free;
        LEntity.Free;
      end;
    end);
end;

procedure TRestController<T, TModel>.Del(Req: THorseRequest; Res: THorseResponse; Next: TProc);
begin
  SafeExecute(Res, procedure
    var
      LEntity: T;
      LId: string;
      LValidate: TValidate;
    begin
      LId := Req.Params['id'];
      LEntity := T.Create;
      try
        if not Self.Load(TObject(LEntity), LId) then
        begin
          Res.Status(THTTPStatus.NotFound);
          Exit;
        end;

        LValidate := Self.Delete(TObject(LEntity));
        
        if LValidate.Success then
          Res.Status(THTTPStatus.NoContent)
        else
          Res.Status(THTTPStatus.BadRequest).Send(LValidate.Message);
      finally
        LEntity.Free;
      end;
    end);
end;

end.
