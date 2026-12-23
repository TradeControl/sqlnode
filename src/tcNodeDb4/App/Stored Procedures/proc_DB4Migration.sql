CREATE PROCEDURE App.proc_DB4Migration
(
    @SourceDb sysname = N'tcNodeDb3',
    @DestinationDb sysname = NULL,
    @ExecSQL bit = 0
)
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;

    BEGIN TRY
        SET @DestinationDb = COALESCE(@DestinationDb, DB_NAME());

        IF DB_ID(@SourceDb) IS NULL
            THROW 51020, 'DB4 migration source database was not found.', 1;

        IF DB_ID(@DestinationDb) IS NULL
            THROW 51021, 'DB4 migration destination database was not found.', 1;

        IF @SourceDb = @DestinationDb
            THROW 51022, 'DB4 migration source and destination databases must differ.', 1;

        DECLARE
            @QuotedSourceDb nvarchar(258) = QUOTENAME(@SourceDb),
            @QuotedDestinationDb nvarchar(258) = QUOTENAME(@DestinationDb),
            @MetadataSql nvarchar(max);

        CREATE TABLE #SchemaMap
        (
            SourceSchema sysname COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY,
            DestinationSchema sysname COLLATE DATABASE_DEFAULT NOT NULL
        );

        INSERT #SchemaMap (SourceSchema, DestinationSchema)
        VALUES
            (N'Activity', N'Object'),
            (N'App', N'App'),
            (N'Cash', N'Cash'),
            (N'dbo', N'dbo'),
            (N'Invoice', N'Invoice'),
            (N'Org', N'Subject'),
            (N'Task', N'Project'),
            (N'Usr', N'Usr'),
            (N'Web', N'Web');

        CREATE TABLE #SourcePolicy
        (
            SourceSchema sysname COLLATE DATABASE_DEFAULT NOT NULL,
            SourceTable sysname COLLATE DATABASE_DEFAULT NOT NULL,
            PolicyCode varchar(10) COLLATE DATABASE_DEFAULT NOT NULL,
            Reason nvarchar(400) COLLATE DATABASE_DEFAULT NOT NULL,
            CONSTRAINT PK_DB4Migration_SourcePolicy
                PRIMARY KEY (SourceSchema, SourceTable)
        );

        INSERT #SourcePolicy (SourceSchema, SourceTable, PolicyCode, Reason)
        VALUES
			(N'App', N'tbDocClass', 'SKIP', N'DB4 document classes are application-owned enum data.'),
			(N'App', N'tbDocType', 'SKIP', N'DB4 document types are application-owned enum data.'),
			(N'App', N'tbEventType', 'SKIP', N'DB4 event types are application-owned enum data.'),
            (N'App', N'tbInstall', 'SKIP', N'DB4 installation history belongs to the destination database.'),
			(N'App', N'tbRounding', 'SKIP', N'DB4 rounding modes are application-owned enum data.'),
            (N'App', N'tbTemplate', 'SKIP', N'DB4 template definitions supersede the legacy template catalogue.'),
			(N'dbo', N'AspNetRoleClaims', 'DISCARD', N'Legacy ASP.NET Identity state is not a transferable tenant credential.'),
			(N'dbo', N'AspNetRoles', 'DISCARD', N'Legacy ASP.NET Identity state is not a transferable tenant credential.'),
			(N'dbo', N'AspNetUserClaims', 'DISCARD', N'Legacy ASP.NET Identity state is not a transferable tenant credential.'),
			(N'dbo', N'AspNetUserLogins', 'DISCARD', N'Legacy ASP.NET Identity state is not a transferable tenant credential.'),
			(N'dbo', N'AspNetUserRoles', 'DISCARD', N'Legacy ASP.NET Identity state is not a transferable tenant credential.'),
			(N'dbo', N'AspNetUsers', 'DISCARD', N'Legacy ASP.NET Identity state is not a transferable tenant credential.'),
			(N'dbo', N'AspNetUserTokens', 'DISCARD', N'Legacy ASP.NET Identity state is not a transferable tenant credential.'),
			(N'Cash', N'tbAssetType', 'SKIP', N'DB4 asset types are application-owned enum data.'),
			(N'Cash', N'tbCategoryType', 'SKIP', N'DB4 category types are application-owned enum data.'),
			(N'Cash', N'tbCoinType', 'SKIP', N'DB4 coin types are application-owned enum data.'),
			(N'Cash', N'tbEntryType', 'SKIP', N'DB4 cash entry types are application-owned enum data.'),
			(N'Cash', N'tbMode', 'SKIP', N'DB4 cash polarities supersede the legacy cash modes.'),
			(N'Cash', N'tbPaymentStatus', 'SKIP', N'DB4 payment statuses are application-owned enum data.'),
			(N'Cash', N'tbStatus', 'SKIP', N'DB4 cash statuses are application-owned enum data.'),
			(N'Cash', N'tbType', 'SKIP', N'DB4 cash types are application-owned enum data.'),
			(N'Invoice', N'tbStatus', 'SKIP', N'DB4 invoice statuses are application-owned enum data.'),
            (N'Org', N'tbContact', 'CUSTOM', N'Contacts are promoted to real Subjects and linked through Subject.tbNamespace.'),
			(N'Org', N'tbAccountType', 'SKIP', N'DB4 account types are application-owned enum data.'),
			(N'Org', N'tbExportType', 'SKIP', N'DB4 export types are application-owned enum data.'),
			(N'Org', N'tbStatus', 'SKIP', N'DB4 subject statuses are application-owned enum data.'),
			(N'Org', N'tbTransmitStatus', 'SKIP', N'DB4 transmission statuses are application-owned enum data.'),
			(N'Task', N'tbOpStatus', 'SKIP', N'DB4 operation statuses are application-owned enum data.'),
			(N'Task', N'tbStatus', 'SKIP', N'DB4 project statuses are application-owned enum data.'),
            (N'Usr', N'tbInterface', 'DISCARD', N'Legacy menu and interface metadata is not used by DB4.'),
            (N'Usr', N'tbMenu', 'DISCARD', N'Legacy menu and interface metadata is not used by DB4.'),
            (N'Usr', N'tbMenuCommand', 'DISCARD', N'Legacy menu and interface metadata is not used by DB4.'),
            (N'Usr', N'tbMenuEntry', 'DISCARD', N'Legacy menu and interface metadata is not used by DB4.'),
            (N'Usr', N'tbMenuOpenMode', 'DISCARD', N'Legacy menu and interface metadata is not used by DB4.'),
            (N'Usr', N'tbMenuUser', 'DISCARD', N'Legacy menu and interface metadata is not used by DB4.'),
            (N'Usr', N'tbMenuView', 'DISCARD', N'Legacy menu and interface metadata is not used by DB4.');

        CREATE TABLE #TableOverride
        (
            SourceSchema sysname COLLATE DATABASE_DEFAULT NOT NULL,
            SourceTable sysname COLLATE DATABASE_DEFAULT NOT NULL,
            DestinationSchema sysname COLLATE DATABASE_DEFAULT NOT NULL,
            DestinationTable sysname COLLATE DATABASE_DEFAULT NOT NULL,
            CONSTRAINT PK_DB4Migration_TableOverride
                PRIMARY KEY NONCLUSTERED (SourceSchema, SourceTable, DestinationSchema, DestinationTable)
        );

        INSERT #TableOverride
            (SourceSchema, SourceTable, DestinationSchema, DestinationTable)
        VALUES
            (N'Activity', N'tbActivity', N'Object', N'tbObject'),
            (N'Cash', N'tbCode', N'Cash', N'tbCode'),
            (N'Cash', N'tbCode', N'Cash', N'tbCategoryCodeMap'),
            (N'Invoice', N'tbMirrorTask', N'Invoice', N'tbMirrorProject'),
            (N'Invoice', N'tbTask', N'Invoice', N'tbProject'),
            (N'Org', N'tbOrg', N'Subject', N'tbSubject'),
            (N'Org', N'tbOrg', N'Subject', N'tbVirtual'),
            (N'Task', N'tbTask', N'Project', N'tbProject');

        CREATE TABLE #TableMap
        (
            MapId int IDENTITY(1, 1) NOT NULL PRIMARY KEY,
            SourceSchema sysname COLLATE DATABASE_DEFAULT NOT NULL,
            SourceTable sysname COLLATE DATABASE_DEFAULT NOT NULL,
            DestinationSchema sysname COLLATE DATABASE_DEFAULT NOT NULL,
            DestinationTable sysname COLLATE DATABASE_DEFAULT NOT NULL,
            CONSTRAINT UQ_DB4Migration_TableMap
                UNIQUE (SourceSchema, SourceTable, DestinationSchema, DestinationTable)
        );

        INSERT #TableMap
            (SourceSchema, SourceTable, DestinationSchema, DestinationTable)
        SELECT SourceSchema, SourceTable, DestinationSchema, DestinationTable
        FROM #TableOverride;

        SET @MetadataSql = N'
            INSERT #TableMap
                (SourceSchema, SourceTable, DestinationSchema, DestinationTable)
            SELECT
                source_schema.name,
                source_table.name,
                schema_map.DestinationSchema,
                source_table.name
            FROM ' + @QuotedSourceDb + N'.sys.tables AS source_table
            JOIN ' + @QuotedSourceDb + N'.sys.schemas AS source_schema
              ON source_schema.schema_id = source_table.schema_id
            JOIN #SchemaMap AS schema_map
              ON schema_map.SourceSchema = source_schema.name
            JOIN ' + @QuotedDestinationDb + N'.sys.schemas AS destination_schema
              ON destination_schema.name = schema_map.DestinationSchema
            JOIN ' + @QuotedDestinationDb + N'.sys.tables AS destination_table
              ON destination_table.schema_id = destination_schema.schema_id
             AND destination_table.name = source_table.name
            WHERE source_table.is_ms_shipped = 0
              AND destination_table.is_ms_shipped = 0
              AND NOT EXISTS
              (
                  SELECT 1
                  FROM #SourcePolicy AS source_policy
                  WHERE source_policy.SourceSchema = source_schema.name
                    AND source_policy.SourceTable = source_table.name
              )
              AND NOT EXISTS
              (
                  SELECT 1
                  FROM #TableOverride AS table_override
                  WHERE table_override.SourceSchema = source_schema.name
                    AND table_override.SourceTable = source_table.name
              );';

        EXEC sys.sp_executesql @MetadataSql;

        CREATE TABLE #ColumnRename
        (
            SourceColumn sysname COLLATE DATABASE_DEFAULT NOT NULL,
            DestinationColumn sysname COLLATE DATABASE_DEFAULT NOT NULL,
            CONSTRAINT PK_DB4Migration_ColumnRename
                PRIMARY KEY (SourceColumn, DestinationColumn)
        );

        INSERT #ColumnRename (SourceColumn, DestinationColumn)
        VALUES
            (N'AccountCode', N'SubjectCode'),
            (N'AccountName', N'SubjectName'),
            (N'AccountSource', N'SubjectSource'),
            (N'ActivityCode', N'ObjectCode'),
            (N'ActivityDescription', N'ObjectDescription'),
            (N'CashAccountCode', N'AccountCode'),
            (N'CashAccountName', N'AccountName'),
            (N'CashMode', N'CashPolarity'),
            (N'CashModeCode', N'CashPolarityCode'),
            (N'ChildTaskCode', N'ChildProjectCode'),
            (N'OrganisationType', N'SubjectType'),
            (N'OrganisationStatusCode', N'SubjectStatusCode'),
            (N'OrganisationTypeCode', N'SubjectTypeCode'),
            (N'ParentTaskCode', N'ParentProjectCode'),
            (N'TaskCode', N'ProjectCode'),
            (N'TaskNotes', N'ProjectNotes'),
            (N'TaskStatus', N'ProjectStatus'),
            (N'TaskStatusCode', N'ProjectStatusCode'),
            (N'TaskTitle', N'ProjectTitle');

        CREATE TABLE #ColumnOverride
        (
            SourceSchema sysname COLLATE DATABASE_DEFAULT NOT NULL,
            SourceTable sysname COLLATE DATABASE_DEFAULT NOT NULL,
            DestinationSchema sysname COLLATE DATABASE_DEFAULT NOT NULL,
            DestinationTable sysname COLLATE DATABASE_DEFAULT NOT NULL,
            DestinationColumn sysname COLLATE DATABASE_DEFAULT NOT NULL,
            SourceExpression nvarchar(max) COLLATE DATABASE_DEFAULT NOT NULL,
            CONSTRAINT PK_DB4Migration_ColumnOverride
                PRIMARY KEY NONCLUSTERED
                (
                    SourceSchema,
                    SourceTable,
                    DestinationSchema,
                    DestinationTable,
                    DestinationColumn
                )
        );

        INSERT #ColumnOverride
            (SourceSchema, SourceTable, DestinationSchema, DestinationTable, DestinationColumn, SourceExpression)
        VALUES
            (N'App', N'tbOptions', N'App', N'tbOptions', N'CategoryVersionId', N'N''CV00000001'''),
            (N'App', N'tbOptions', N'App', N'tbOptions', N'JurisdictionCode', N'N''UK'''),
            (N'Cash', N'tbCategory', N'Cash', N'tbCategory', N'VersionId', N'N''CV00000001'''),
            (N'Cash', N'tbCategoryTotal', N'Cash', N'tbCategoryTotal', N'VersionId', N'N''CV00000001'''),
            (N'Cash', N'tbCode', N'Cash', N'tbCategoryCodeMap', N'VersionId', N'N''CV00000001'''),
            (N'Cash', N'tbPayment', N'Cash', N'tbPayment', N'AccountCode', N'src.[CashAccountCode]'),
            (N'Cash', N'tbPayment', N'Cash', N'tbPayment', N'SubjectCode', N'src.[AccountCode]'),
            (N'Invoice', N'tbEntry', N'Invoice', N'tbEntry', N'EntryId', N'CONCAT(N''DB3-'', RIGHT(REPLICATE(N''0'', 16) + CONVERT(nvarchar(16), ROW_NUMBER() OVER (ORDER BY src.AccountCode, src.CashCode)), 16))'),
            (N'Org', N'tbAccount', N'Subject', N'tbAccount', N'AccountCode', N'src.[CashAccountCode]'),
            (N'Org', N'tbAccount', N'Subject', N'tbAccount', N'AccountName', N'src.[CashAccountName]'),
            (N'Org', N'tbAccount', N'Subject', N'tbAccount', N'SubjectCode', N'src.[AccountCode]');

        CREATE TABLE #ColumnMap
        (
            MapId int NOT NULL,
            DestinationColumn sysname COLLATE DATABASE_DEFAULT NOT NULL,
            SourceExpression nvarchar(max) COLLATE DATABASE_DEFAULT NOT NULL,
            DestinationColumnId int NOT NULL,
            IsIdentity bit NOT NULL,
            IsPrimaryKey bit NOT NULL,
            CONSTRAINT PK_DB4Migration_ColumnMap
                PRIMARY KEY (MapId, DestinationColumn)
        );

        SET @MetadataSql = N'
            INSERT #ColumnMap
                (MapId, DestinationColumn, SourceExpression, DestinationColumnId, IsIdentity, IsPrimaryKey)
            SELECT
                table_map.MapId,
                destination_column.name,
                COALESCE
                (
                    column_override.SourceExpression,
                    N''src.'' + QUOTENAME(source_column.name)
                ),
                destination_column.column_id,
                destination_column.is_identity,
                CONVERT
                (
                    bit,
                    CASE WHEN primary_key_column.column_id IS NULL THEN 0 ELSE 1 END
                )
            FROM #TableMap AS table_map
            JOIN ' + @QuotedDestinationDb + N'.sys.schemas AS destination_schema
              ON destination_schema.name = table_map.DestinationSchema
            JOIN ' + @QuotedDestinationDb + N'.sys.tables AS destination_table
              ON destination_table.schema_id = destination_schema.schema_id
             AND destination_table.name = table_map.DestinationTable
            JOIN ' + @QuotedDestinationDb + N'.sys.columns AS destination_column
              ON destination_column.object_id = destination_table.object_id
            OUTER APPLY
            (
                SELECT TOP (1) candidate.name
                FROM ' + @QuotedSourceDb + N'.sys.schemas AS source_schema
                JOIN ' + @QuotedSourceDb + N'.sys.tables AS source_table
                  ON source_table.schema_id = source_schema.schema_id
                JOIN ' + @QuotedSourceDb + N'.sys.columns AS candidate
                  ON candidate.object_id = source_table.object_id
                LEFT JOIN #ColumnRename AS column_rename
                  ON column_rename.SourceColumn = candidate.name
                 AND column_rename.DestinationColumn = destination_column.name
                WHERE source_schema.name = table_map.SourceSchema
                  AND source_table.name = table_map.SourceTable
                  AND (candidate.name = destination_column.name OR column_rename.SourceColumn IS NOT NULL)
                  AND candidate.is_computed = 0
                  AND candidate.system_type_id <> 189
                ORDER BY CASE WHEN candidate.name = destination_column.name THEN 0 ELSE 1 END,
                         candidate.column_id
            ) AS source_column
            LEFT JOIN #ColumnOverride AS column_override
              ON column_override.SourceSchema = table_map.SourceSchema
             AND column_override.SourceTable = table_map.SourceTable
             AND column_override.DestinationSchema = table_map.DestinationSchema
             AND column_override.DestinationTable = table_map.DestinationTable
             AND column_override.DestinationColumn = destination_column.name
            OUTER APPLY
            (
                SELECT index_column.column_id
                FROM ' + @QuotedDestinationDb + N'.sys.indexes AS destination_index
                JOIN ' + @QuotedDestinationDb + N'.sys.index_columns AS index_column
                  ON index_column.object_id = destination_index.object_id
                 AND index_column.index_id = destination_index.index_id
                WHERE destination_index.object_id = destination_table.object_id
                  AND destination_index.is_primary_key = 1
                  AND index_column.column_id = destination_column.column_id
            ) AS primary_key_column
            WHERE destination_column.is_computed = 0
              AND destination_column.system_type_id <> 189
              AND (source_column.name IS NOT NULL OR column_override.SourceExpression IS NOT NULL);';

        EXEC sys.sp_executesql @MetadataSql;

        CREATE TABLE #Issue
        (
            Severity tinyint NOT NULL,
            IssueCode varchar(40) NOT NULL,
            SourceObject nvarchar(517) NULL,
            DestinationObject nvarchar(517) NULL,
            Detail nvarchar(max) NOT NULL
        );

        SET @MetadataSql = N'
            INSERT #Issue (Severity, IssueCode, SourceObject, DestinationObject, Detail)
            SELECT
                16,
                ''REQUIRED_COLUMN_UNMAPPED'',
                QUOTENAME(table_map.SourceSchema) + N''.'' + QUOTENAME(table_map.SourceTable),
                QUOTENAME(table_map.DestinationSchema) + N''.'' + QUOTENAME(table_map.DestinationTable),
                N''Required destination column '' + QUOTENAME(destination_column.name) + N'' has no source mapping or default.''
            FROM #TableMap AS table_map
            JOIN ' + @QuotedDestinationDb + N'.sys.schemas AS destination_schema
              ON destination_schema.name = table_map.DestinationSchema
            JOIN ' + @QuotedDestinationDb + N'.sys.tables AS destination_table
              ON destination_table.schema_id = destination_schema.schema_id
             AND destination_table.name = table_map.DestinationTable
            JOIN ' + @QuotedDestinationDb + N'.sys.columns AS destination_column
              ON destination_column.object_id = destination_table.object_id
            LEFT JOIN #ColumnMap AS column_map
              ON column_map.MapId = table_map.MapId
             AND column_map.DestinationColumn = destination_column.name
            WHERE column_map.MapId IS NULL
              AND destination_column.is_nullable = 0
              AND destination_column.is_identity = 0
              AND destination_column.is_computed = 0
              AND destination_column.system_type_id <> 189
              AND destination_column.default_object_id = 0;

            INSERT #Issue (Severity, IssueCode, SourceObject, DestinationObject, Detail)
            SELECT
                16,
                ''PRIMARY_KEY_UNMAPPED'',
                QUOTENAME(table_map.SourceSchema) + N''.'' + QUOTENAME(table_map.SourceTable),
                QUOTENAME(table_map.DestinationSchema) + N''.'' + QUOTENAME(table_map.DestinationTable),
                N''Primary-key column '' + QUOTENAME(destination_column.name) + N'' has no source mapping.''
            FROM #TableMap AS table_map
            JOIN ' + @QuotedDestinationDb + N'.sys.schemas AS destination_schema
              ON destination_schema.name = table_map.DestinationSchema
            JOIN ' + @QuotedDestinationDb + N'.sys.tables AS destination_table
              ON destination_table.schema_id = destination_schema.schema_id
             AND destination_table.name = table_map.DestinationTable
            JOIN ' + @QuotedDestinationDb + N'.sys.indexes AS destination_index
              ON destination_index.object_id = destination_table.object_id
             AND destination_index.is_primary_key = 1
            JOIN ' + @QuotedDestinationDb + N'.sys.index_columns AS index_column
              ON index_column.object_id = destination_index.object_id
             AND index_column.index_id = destination_index.index_id
            JOIN ' + @QuotedDestinationDb + N'.sys.columns AS destination_column
              ON destination_column.object_id = index_column.object_id
             AND destination_column.column_id = index_column.column_id
            LEFT JOIN #ColumnMap AS column_map
              ON column_map.MapId = table_map.MapId
             AND column_map.DestinationColumn = destination_column.name
            WHERE column_map.MapId IS NULL;';

        EXEC sys.sp_executesql @MetadataSql;

        SET @MetadataSql = N'
            INSERT #Issue (Severity, IssueCode, SourceObject, DestinationObject, Detail)
            SELECT
                10,
                ''SOURCE_TABLE_UNMAPPED'',
                QUOTENAME(source_schema.name) + N''.'' + QUOTENAME(source_table.name),
                NULL,
                N''Source table is not part of the DB4 migration map; rows require an explicit migration decision.''
            FROM ' + @QuotedSourceDb + N'.sys.tables AS source_table
            JOIN ' + @QuotedSourceDb + N'.sys.schemas AS source_schema
              ON source_schema.schema_id = source_table.schema_id
            WHERE source_table.is_ms_shipped = 0
              AND NOT EXISTS
              (
                  SELECT 1
                  FROM #SourcePolicy AS source_policy
                  WHERE source_policy.SourceSchema = source_schema.name
                    AND source_policy.SourceTable = source_table.name
              )
              AND NOT EXISTS
              (
                  SELECT 1
                  FROM #TableMap AS table_map
                  WHERE table_map.SourceSchema = source_schema.name
                    AND table_map.SourceTable = source_table.name
              );';

        EXEC sys.sp_executesql @MetadataSql;

        INSERT #Issue (Severity, IssueCode, SourceObject, DestinationObject, Detail)
        SELECT
            0,
            CASE PolicyCode
                WHEN 'DISCARD' THEN 'SOURCE_TABLE_DISCARDED'
                WHEN 'SKIP' THEN 'SOURCE_TABLE_SKIPPED'
                ELSE 'SOURCE_TABLE_CUSTOM'
            END,
            QUOTENAME(SourceSchema) + N'.' + QUOTENAME(SourceTable),
            NULL,
            Reason
        FROM #SourcePolicy;

        IF EXISTS (SELECT 1 FROM #Issue WHERE Severity >= 16)
        BEGIN
            SELECT Severity, IssueCode, SourceObject, DestinationObject, Detail
            FROM #Issue
            ORDER BY Severity DESC, SourceObject, DestinationObject, IssueCode;

            THROW 51023, 'DB4 migration metadata validation failed.', 1;
        END;

        CREATE TABLE #Script
        (
            StepId int IDENTITY(1, 1) NOT NULL PRIMARY KEY,
            SqlStatement nvarchar(max) COLLATE DATABASE_DEFAULT NOT NULL
        );

        INSERT #Script (SqlStatement)
        VALUES
            (N'SET ANSI_NULLS, ANSI_PADDING, ANSI_WARNINGS, ARITHABORT, CONCAT_NULL_YIELDS_NULL, QUOTED_IDENTIFIER ON;'),
            (N'SET NUMERIC_ROUNDABORT OFF;'),
            (N'SET NOCOUNT, XACT_ABORT ON;'),
            (N'BEGIN TRY'),
            (N'    BEGIN TRANSACTION;'),
            (N'    IF EXISTS (SELECT 1 FROM ' + @QuotedDestinationDb + N'.Subject.tbSubject) OR EXISTS (SELECT 1 FROM ' + @QuotedDestinationDb + N'.Project.tbProject) OR EXISTS (SELECT 1 FROM ' + @QuotedDestinationDb + N'.Invoice.tbInvoice) OR EXISTS (SELECT 1 FROM ' + @QuotedDestinationDb + N'.Cash.tbPayment) THROW 51024, ''DB4 migration destination contains business data.'', 1;'),
            (N'    EXEC ' + @QuotedDestinationDb + N'.App.proc_NodeDataInit;');

        SET @MetadataSql = N'
            INSERT #Script (SqlStatement)
            SELECT N''    ALTER TABLE '' + QUOTENAME(@DestinationDb) + N''.'' +
                   QUOTENAME(destination_schema.name) + N''.'' + QUOTENAME(destination_table.name) +
                   N'' NOCHECK CONSTRAINT '' + QUOTENAME(foreign_key.name) + N'';''
            FROM ' + @QuotedDestinationDb + N'.sys.foreign_keys AS foreign_key
            JOIN ' + @QuotedDestinationDb + N'.sys.tables AS destination_table
              ON destination_table.object_id = foreign_key.parent_object_id
            JOIN ' + @QuotedDestinationDb + N'.sys.schemas AS destination_schema
              ON destination_schema.schema_id = destination_table.schema_id
            WHERE foreign_key.is_disabled = 0
            ORDER BY destination_schema.name, destination_table.name, foreign_key.name;

            INSERT #Script (SqlStatement)
            SELECT N''    EXEC '' + QUOTENAME(@DestinationDb) +
                   N''.sys.sp_executesql N''''DISABLE TRIGGER '' + QUOTENAME(destination_trigger.name) +
                   N'' ON '' + QUOTENAME(destination_schema.name) + N''.'' +
                   QUOTENAME(destination_table.name) + N'';'''';''
            FROM ' + @QuotedDestinationDb + N'.sys.triggers AS destination_trigger
            JOIN ' + @QuotedDestinationDb + N'.sys.tables AS destination_table
              ON destination_table.object_id = destination_trigger.parent_id
            JOIN ' + @QuotedDestinationDb + N'.sys.schemas AS destination_schema
              ON destination_schema.schema_id = destination_table.schema_id
            WHERE destination_trigger.parent_class = 1
              AND destination_trigger.is_disabled = 0
            ORDER BY destination_schema.name, destination_table.name, destination_trigger.name;';

        EXEC sys.sp_executesql
            @MetadataSql,
            N'@DestinationDb sysname',
            @DestinationDb = @DestinationDb;

        INSERT #Script (SqlStatement)
        VALUES
        (
            N'    MERGE ' + @QuotedDestinationDb + N'.Cash.tbCategoryVersion AS dst
    USING
    (
        SELECT N''CV00000001'' AS VersionId,
               CONVERT(smallint, 1) AS VersionStatusCode,
               N''Migrated DB3 category tree'' AS Description,
               CONVERT(date, GETDATE()) AS EffectiveFromOn,
               (SELECT TOP (1) UserId FROM ' + @QuotedSourceDb + N'.Usr.tbUser ORDER BY UserId) AS CreatedByUserId
    ) AS src
       ON src.VersionId = dst.VersionId
    WHEN MATCHED THEN
        UPDATE SET VersionStatusCode = src.VersionStatusCode,
                   Description = src.Description,
                   EffectiveFromOn = src.EffectiveFromOn,
                   CreatedByUserId = src.CreatedByUserId
    WHEN NOT MATCHED THEN
        INSERT (VersionId, VersionStatusCode, Description, EffectiveFromOn, CreatedByUserId)
        VALUES (src.VersionId, src.VersionStatusCode, src.Description, src.EffectiveFromOn, src.CreatedByUserId);'
        );

        DECLARE
            @MapId int,
            @SourceSchema sysname,
            @SourceTable sysname,
            @DestinationSchema sysname,
            @DestinationTable sysname,
            @DestinationColumns nvarchar(max),
            @SourceProjection nvarchar(max),
            @InsertValues nvarchar(max),
            @MatchPredicate nvarchar(max),
            @UpdateSet nvarchar(max),
            @SourceFilter nvarchar(max),
            @MergeSql nvarchar(max),
            @HasIdentity bit;

        DECLARE map_cursor CURSOR LOCAL FAST_FORWARD FOR
            SELECT MapId, SourceSchema, SourceTable, DestinationSchema, DestinationTable
            FROM #TableMap
            ORDER BY DestinationSchema, DestinationTable, SourceSchema, SourceTable;

        OPEN map_cursor;
        FETCH NEXT FROM map_cursor
            INTO @MapId, @SourceSchema, @SourceTable, @DestinationSchema, @DestinationTable;

        WHILE @@FETCH_STATUS = 0
        BEGIN
            SELECT
                @DestinationColumns = STRING_AGG(CONVERT(nvarchar(max), QUOTENAME(DestinationColumn)), N', ')
                    WITHIN GROUP (ORDER BY DestinationColumnId),
                @SourceProjection = STRING_AGG(CONVERT(nvarchar(max), SourceExpression + N' AS ' + QUOTENAME(DestinationColumn)), N', ')
                    WITHIN GROUP (ORDER BY DestinationColumnId),
                @InsertValues = STRING_AGG(CONVERT(nvarchar(max), N'src.' + QUOTENAME(DestinationColumn)), N', ')
                    WITHIN GROUP (ORDER BY DestinationColumnId),
                @HasIdentity = CONVERT(bit, MAX(CONVERT(tinyint, IsIdentity)))
            FROM #ColumnMap
            WHERE MapId = @MapId;

            SELECT @MatchPredicate = STRING_AGG
            (
                CONVERT(nvarchar(max), N'dst.' + QUOTENAME(DestinationColumn) + N' = src.' + QUOTENAME(DestinationColumn)),
                N' AND '
            ) WITHIN GROUP (ORDER BY DestinationColumnId)
            FROM #ColumnMap
            WHERE MapId = @MapId
              AND IsPrimaryKey = 1;

            SELECT @UpdateSet = STRING_AGG
            (
                CONVERT(nvarchar(max), N'dst.' + QUOTENAME(DestinationColumn) + N' = src.' + QUOTENAME(DestinationColumn)),
                N', '
            ) WITHIN GROUP (ORDER BY DestinationColumnId)
            FROM #ColumnMap
            WHERE MapId = @MapId
              AND IsPrimaryKey = 0
              AND IsIdentity = 0;

            SET @SourceFilter = CASE
                WHEN @SourceSchema = N'Org' AND @SourceTable = N'tbAccount'
                    THEN N' WHERE src.AccountTypeCode <> 1'
                WHEN @SourceSchema = N'Cash' AND @SourceTable = N'tbPayment'
                    THEN N' WHERE NOT EXISTS
                    (
                        SELECT 1
                        FROM ' + @QuotedSourceDb + N'.Org.tbAccount AS source_account
                        WHERE source_account.CashAccountCode = src.CashAccountCode
                          AND source_account.AccountTypeCode = 1
                    )'
                ELSE N''
            END;

            SET @MergeSql = N'    ' +
                CASE WHEN @HasIdentity = 1
                    THEN N'SET IDENTITY_INSERT ' + @QuotedDestinationDb + N'.' + QUOTENAME(@DestinationSchema) + N'.' + QUOTENAME(@DestinationTable) + N' ON;' + CHAR(13) + CHAR(10) + N'    '
                    ELSE N''
                END +
                N'MERGE ' + @QuotedDestinationDb + N'.' + QUOTENAME(@DestinationSchema) + N'.' + QUOTENAME(@DestinationTable) + N' AS dst' + CHAR(13) + CHAR(10) +
                N'    USING (SELECT ' + @SourceProjection + N' FROM ' + @QuotedSourceDb + N'.' + QUOTENAME(@SourceSchema) + N'.' + QUOTENAME(@SourceTable) + N' AS src' + @SourceFilter + N') AS src' + CHAR(13) + CHAR(10) +
                N'       ON ' + @MatchPredicate + CHAR(13) + CHAR(10) +
                CASE WHEN @UpdateSet IS NULL THEN N'' ELSE N'    WHEN MATCHED THEN UPDATE SET ' + @UpdateSet + CHAR(13) + CHAR(10) END +
                N'    WHEN NOT MATCHED THEN INSERT (' + @DestinationColumns + N') VALUES (' + @InsertValues + N');' +
                CASE WHEN @HasIdentity = 1
                    THEN CHAR(13) + CHAR(10) + N'    SET IDENTITY_INSERT ' + @QuotedDestinationDb + N'.' + QUOTENAME(@DestinationSchema) + N'.' + QUOTENAME(@DestinationTable) + N' OFF;'
                    ELSE N''
                END;

            INSERT #Script (SqlStatement) VALUES (@MergeSql);

            FETCH NEXT FROM map_cursor
                INTO @MapId, @SourceSchema, @SourceTable, @DestinationSchema, @DestinationTable;
        END;

        CLOSE map_cursor;
        DEALLOCATE map_cursor;

        INSERT #Script (SqlStatement)
        VALUES
        (
            N'    -- DB3 and DB4 use different names for business-tax adjustments
    -- and opposite signs for VAT adjustments. Preserve the DB3 accounting
    -- meaning explicitly after the generic same-name column migration.
    UPDATE destination_period
    SET BusinessTaxAdjustment = source_period.TaxAdjustment,
        BusinessTaxAdjustmentNote = CASE
            WHEN source_period.TaxAdjustment = 0 THEN NULL
            ELSE N''Migrated from DB3 App.tbYearPeriod.TaxAdjustment''
        END,
        VatAdjustment = source_period.VatAdjustment * -1,
        VatAdjustmentNote = CASE
            WHEN source_period.VatAdjustment = 0 THEN NULL
            ELSE N''Migrated from DB3 App.tbYearPeriod.VatAdjustment; sign converted to DB4 convention''
        END
    FROM ' + @QuotedDestinationDb + N'.App.tbYearPeriod destination_period
    JOIN ' + @QuotedSourceDb + N'.App.tbYearPeriod source_period
      ON source_period.YearNumber = destination_period.YearNumber
     AND source_period.StartOn = destination_period.StartOn;'
        );

        INSERT #Script (SqlStatement)
        VALUES
        (
            N'    -- Period generation normally provisions the UK Corporation Tax
    -- extension. DB3 migration imports periods directly, so provision any
    -- missing statutory parameters after the years and periods exist.
    IF ' + @QuotedDestinationDb + N'.Cash.fnGetBizTaxType() = 0
       AND EXISTS
       (
           SELECT 1
           FROM ' + @QuotedDestinationDb + N'.App.tbOptions
           WHERE JurisdictionCode = N''UK''
       )
    BEGIN
        INSERT INTO ' + @QuotedDestinationDb + N'.App.tbYearPeriodTaxUk
        (
            YearNumber, StartOn,
            CorporationTaxMainRate, CorporationTaxSmallProfitsRate,
            CorporationTaxMarginalReliefFraction,
            CorporationTaxLowerLimit, CorporationTaxUpperLimit
        )
        SELECT period.YearNumber, period.StartOn,
            seed.CorporationTaxMainRate,
            seed.CorporationTaxSmallProfitsRate,
            seed.CorporationTaxMarginalReliefFraction,
            seed.CorporationTaxLowerLimit,
            seed.CorporationTaxUpperLimit
        FROM ' + @QuotedDestinationDb + N'.App.tbYearPeriod AS period
        CROSS APPLY
        (
            SELECT TOP (1) ledger.*
            FROM ' + @QuotedDestinationDb + N'.App.vwYearPeriodTaxUkSeed AS ledger
            WHERE period.StartOn >= ledger.EffectiveFrom
            ORDER BY ledger.EffectiveFrom DESC, ledger.SQLBuild DESC
        ) AS seed
        WHERE NOT EXISTS
        (
            SELECT 1
            FROM ' + @QuotedDestinationDb + N'.App.tbYearPeriodTaxUk AS existing
            WHERE existing.YearNumber = period.YearNumber
              AND existing.StartOn = period.StartOn
        );
    END;'
        );

        INSERT #Script (SqlStatement)
        VALUES
        (
            N'    -- Dummy bank accounts are not operational DB4 accounts, but their
    -- settlement effect must not disappear. Translate each discarded DB3 dummy
    -- payment into a dated, zero-cash migration adjustment before rebuilding the
    -- affected Subject. A paid-out dummy payment becomes a debit note and a
    -- paid-in dummy payment becomes a credit note.
    INSERT INTO ' + @QuotedDestinationDb + N'.Invoice.tbInvoice
    (
        InvoiceNumber, UserId, SubjectCode, InvoiceTypeCode, InvoiceStatusCode,
        InvoicedOn, ExpectedOn, DueOn, PaymentTerms, Notes,
        Printed, Spooled, InvoiceValue, TaxValue, PaidValue, PaidTaxValue
    )
    SELECT
        CONCAT
        (
            N''D3A'',
            LEFT(CONVERT(varchar(64), HASHBYTES(''SHA2_256'', payment.PaymentCode), 2), 17)
        ),
        payment.UserId,
        payment.AccountCode,
        CASE WHEN payment.PaidOutValue > payment.PaidInValue THEN CONVERT(smallint, 3) ELSE CONVERT(smallint, 1) END,
        CONVERT(smallint, 1),
        payment.PaidOn, payment.PaidOn, payment.PaidOn,
        N''DB3 dummy-account migration adjustment'',
        CONCAT
        (
            N''DB3 dummy-account migration adjustment. Source payment: '',
            payment.PaymentCode,
            CASE
                WHEN NULLIF(payment.PaymentReference, N'''') IS NULL THEN N''''
                ELSE CONCAT(N''. Reference: '', payment.PaymentReference)
            END
        ),
        CONVERT(bit, 0), CONVERT(bit, 0),
        ABS(payment.PaidInValue - payment.PaidOutValue), 0, 0, 0
    FROM ' + @QuotedSourceDb + N'.Cash.tbPayment AS payment
    JOIN ' + @QuotedSourceDb + N'.Org.tbAccount AS account
      ON account.CashAccountCode = payment.CashAccountCode
    WHERE account.AccountTypeCode = 1
      AND payment.PaidInValue <> payment.PaidOutValue;

    INSERT INTO ' + @QuotedDestinationDb + N'.Invoice.tbItem
    (
        InvoiceNumber, CashCode, TaxCode, ItemReference,
        TotalValue, InvoiceValue, TaxValue
    )
    SELECT
        CONCAT
        (
            N''D3A'',
            LEFT(CONVERT(varchar(64), HASHBYTES(''SHA2_256'', payment.PaymentCode), 2), 17)
        ),
        payment.CashCode,
        payment.TaxCode,
        CONCAT(N''DB3 source payment '', payment.PaymentCode),
        ABS(payment.PaidInValue - payment.PaidOutValue),
        ABS(payment.PaidInValue - payment.PaidOutValue),
        0
    FROM ' + @QuotedSourceDb + N'.Cash.tbPayment AS payment
    JOIN ' + @QuotedSourceDb + N'.Org.tbAccount AS account
      ON account.CashAccountCode = payment.CashAccountCode
    WHERE account.AccountTypeCode = 1
      AND payment.PaidInValue <> payment.PaidOutValue;

    IF
    (
        SELECT COUNT_BIG(*)
        FROM ' + @QuotedDestinationDb + N'.Invoice.tbInvoice
        WHERE InvoiceNumber LIKE N''D3A%''
          AND PaymentTerms = N''DB3 dummy-account migration adjustment''
    ) <>
    (
        SELECT COUNT_BIG(*)
        FROM ' + @QuotedSourceDb + N'.Cash.tbPayment AS payment
        JOIN ' + @QuotedSourceDb + N'.Org.tbAccount AS account
          ON account.CashAccountCode = payment.CashAccountCode
        WHERE account.AccountTypeCode = 1
          AND payment.PaidInValue <> payment.PaidOutValue
    )
        THROW 51028, ''DB3 dummy-account migration adjustments are incomplete.'', 1;

    DECLARE @DummySubjectCode nvarchar(50);
    DECLARE dummy_subjects CURSOR LOCAL FAST_FORWARD FOR
        SELECT DISTINCT payment.AccountCode
        FROM ' + @QuotedSourceDb + N'.Cash.tbPayment AS payment
        JOIN ' + @QuotedSourceDb + N'.Org.tbAccount AS account
          ON account.CashAccountCode = payment.CashAccountCode
        WHERE account.AccountTypeCode = 1
        ORDER BY payment.AccountCode;

    OPEN dummy_subjects;
    FETCH NEXT FROM dummy_subjects INTO @DummySubjectCode;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC ' + @QuotedDestinationDb + N'.Subject.proc_Rebuild
            @SubjectCode = @DummySubjectCode;
        FETCH NEXT FROM dummy_subjects INTO @DummySubjectCode;
    END;
    CLOSE dummy_subjects;
    DEALLOCATE dummy_subjects;'
        );

        INSERT #Script (SqlStatement)
        VALUES
        (
            N'    MERGE ' + @QuotedDestinationDb + N'.Cash.tbCategoryRoot AS dst
    USING
    (
        SELECT N''CV00000001'' AS VersionId, CONVERT(smallint, 0) AS RootTypeCode, NetProfitCode AS CategoryCode
        FROM ' + @QuotedSourceDb + N'.App.tbOptions
        WHERE NetProfitCode IS NOT NULL
        UNION ALL
        SELECT N''CV00000001'', CONVERT(smallint, 1), VatCategoryCode
        FROM ' + @QuotedSourceDb + N'.App.tbOptions
        WHERE VatCategoryCode IS NOT NULL
    ) AS src
       ON src.VersionId = dst.VersionId
      AND src.RootTypeCode = dst.RootTypeCode
    WHEN MATCHED THEN UPDATE SET CategoryCode = src.CategoryCode
    WHEN NOT MATCHED THEN
        INSERT (VersionId, RootTypeCode, CategoryCode)
        VALUES (src.VersionId, src.RootTypeCode, src.CategoryCode);'
        );

        INSERT #Script (SqlStatement)
        VALUES
        (
            CONVERT(nvarchar(max), N'    DECLARE
        @ContactParentSubjectCode nvarchar(50),
        @ContactName nvarchar(100),
        @ContactSubjectCode nvarchar(50),
        @ContactFileAs nvarchar(100),
        @ContactOnMailingList bit,
        @ContactNameTitle nvarchar(25),
        @ContactNickName nvarchar(100),
        @ContactJobTitle nvarchar(100),
        @ContactPhoneNumber nvarchar(50),
        @ContactMobileNumber nvarchar(50),
        @ContactEmailAddress nvarchar(255),
        @ContactHobby nvarchar(50),
        @ContactDateOfBirth datetime,
        @ContactDepartment nvarchar(50),
        @ContactSpouseName nvarchar(50),
        @ContactHomeNumber nvarchar(50),
        @ContactInformation nvarchar(max),
        @ContactPhoto varbinary(max),
        @ContactInsertedBy nvarchar(50),
        @ContactInsertedOn datetime,
        @ContactUpdatedBy nvarchar(50),
        @ContactUpdatedOn datetime;

    DECLARE contact_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT
            AccountCode,
            ContactName,
            FileAs,
            OnMailingList,
            NameTitle,
            NickName,
            JobTitle,
            PhoneNumber,
            MobileNumber,
            EmailAddress,
            Hobby,
            DateOfBirth,
            Department,
            SpouseName,
            HomeNumber,
            CONVERT(nvarchar(max), Information),
            CONVERT(varbinary(max), Photo),
            InsertedBy,
            InsertedOn,
            UpdatedBy,
            UpdatedOn
        FROM ') + @QuotedSourceDb + N'.Org.tbContact
        ORDER BY AccountCode, ContactName;

    OPEN contact_cursor;
    FETCH NEXT FROM contact_cursor INTO
        @ContactParentSubjectCode, @ContactName, @ContactFileAs, @ContactOnMailingList,
        @ContactNameTitle, @ContactNickName, @ContactJobTitle, @ContactPhoneNumber,
        @ContactMobileNumber, @ContactEmailAddress, @ContactHobby, @ContactDateOfBirth,
        @ContactDepartment, @ContactSpouseName, @ContactHomeNumber, @ContactInformation,
        @ContactPhoto, @ContactInsertedBy, @ContactInsertedOn, @ContactUpdatedBy, @ContactUpdatedOn;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @ContactSubjectCode = NULL;

        EXEC ' + @QuotedDestinationDb + N'.Subject.proc_AddContact
            @SubjectCode = @ContactParentSubjectCode,
            @ContactName = @ContactName;

        SELECT TOP (1) @ContactSubjectCode = s.SubjectCode
        FROM ' + @QuotedDestinationDb + N'.Subject.tbNamespace AS ns
        JOIN ' + @QuotedDestinationDb + N'.Subject.tbSubject AS s
          ON s.SubjectCode = ns.ChildSubjectCode
        WHERE ns.ParentSubjectCode = @ContactParentSubjectCode
          AND s.SubjectName = @ContactName
        ORDER BY ns.Ordinal;

        IF @ContactSubjectCode IS NULL
            THROW 51025, ''DB3 contact could not be linked to its parent Subject.'', 1;

        UPDATE r
        SET FileAs = @ContactFileAs,
            OnMailingList = @ContactOnMailingList,
            NameTitle = @ContactNameTitle,
            NickName = @ContactNickName,
            JobTitle = @ContactJobTitle,
            PhoneNumber = @ContactPhoneNumber,
            MobileNumber = @ContactMobileNumber,
            EmailAddress = @ContactEmailAddress,
            Hobby = @ContactHobby,
            DateOfBirth = @ContactDateOfBirth,
            Department = @ContactDepartment,
            SpouseName = @ContactSpouseName,
            HomeNumber = @ContactHomeNumber,
            Information = @ContactInformation,
            Photo = @ContactPhoto
        FROM ' + @QuotedDestinationDb + N'.Subject.tbReal AS r
        WHERE r.SubjectCode = @ContactSubjectCode;

        UPDATE s
        SET InsertedBy = @ContactInsertedBy,
            InsertedOn = @ContactInsertedOn,
            UpdatedBy = @ContactUpdatedBy,
            UpdatedOn = @ContactUpdatedOn
        FROM ' + @QuotedDestinationDb + N'.Subject.tbSubject AS s
        WHERE s.SubjectCode = @ContactSubjectCode;

        FETCH NEXT FROM contact_cursor INTO
            @ContactParentSubjectCode, @ContactName, @ContactFileAs, @ContactOnMailingList,
            @ContactNameTitle, @ContactNickName, @ContactJobTitle, @ContactPhoneNumber,
            @ContactMobileNumber, @ContactEmailAddress, @ContactHobby, @ContactDateOfBirth,
            @ContactDepartment, @ContactSpouseName, @ContactHomeNumber, @ContactInformation,
            @ContactPhoto, @ContactInsertedBy, @ContactInsertedOn, @ContactUpdatedBy, @ContactUpdatedOn;
    END;

    CLOSE contact_cursor;
    DEALLOCATE contact_cursor;

    UPDATE ns
    SET IsDefault = 1
    FROM ' + @QuotedDestinationDb + N'.Subject.tbNamespace AS ns
    WHERE ns.Ordinal =
    (
        SELECT MIN(candidate.Ordinal)
        FROM ' + @QuotedDestinationDb + N'.Subject.tbNamespace AS candidate
        WHERE candidate.ParentSubjectCode = ns.ParentSubjectCode
    )
      AND NOT EXISTS
      (
          SELECT 1
          FROM ' + @QuotedDestinationDb + N'.Subject.tbNamespace AS current_default
          WHERE current_default.ParentSubjectCode = ns.ParentSubjectCode
            AND current_default.IsDefault <> 0
      );'
        );

        INSERT #Script (SqlStatement)
        VALUES
        (
            N'    -- DB3 does not have per-tax-type enablement. Preserve Corporation
    -- Tax for a company, disable DB4-only sole-trader alternatives, and derive
    -- VAT enablement from a usable nine-digit legacy registration rather than
    -- inheriting the DB4 seed default.
    DECLARE @MigratedVatNumber nvarchar(50);

    SELECT @MigratedVatNumber = REPLACE(REPLACE(UPPER(LTRIM(RTRIM(subject.VatNumber))), N''GB'', N''''), N'' '', N'''')
    FROM ' + @QuotedSourceDb + N'.App.tbOptions AS options
    JOIN ' + @QuotedSourceDb + N'.Org.tbOrg AS subject
      ON subject.AccountCode = options.AccountCode;

    SET @MigratedVatNumber = CASE
        WHEN LEN(@MigratedVatNumber) = 9
         AND @MigratedVatNumber NOT LIKE N''%[^0-9]%''
            THEN @MigratedVatNumber
        ELSE NULL
    END;

    UPDATE destination_subject
    SET VatNumber = @MigratedVatNumber
    FROM ' + @QuotedDestinationDb + N'.Subject.tbVirtual AS destination_subject
    JOIN ' + @QuotedDestinationDb + N'.App.tbOptions AS destination_options
      ON destination_options.SubjectCode = destination_subject.SubjectCode;

    UPDATE ' + @QuotedDestinationDb + N'.Cash.tbTaxType
    SET IsEnabled = CASE TaxTypeCode
        WHEN 0 THEN 1
        WHEN 1 THEN CASE WHEN @MigratedVatNumber IS NULL THEN 0 ELSE 1 END
        ELSE 0
    END
    WHERE TaxTypeCode IN (0, 1, 4, 5);'
        );

        SET @MetadataSql = N'
            INSERT #Script (SqlStatement)
            SELECT N''    EXEC '' + QUOTENAME(@DestinationDb) +
                   N''.sys.sp_executesql N''''ENABLE TRIGGER '' + QUOTENAME(destination_trigger.name) +
                   N'' ON '' + QUOTENAME(destination_schema.name) + N''.'' +
                   QUOTENAME(destination_table.name) + N'';'''';''
            FROM ' + @QuotedDestinationDb + N'.sys.triggers AS destination_trigger
            JOIN ' + @QuotedDestinationDb + N'.sys.tables AS destination_table
              ON destination_table.object_id = destination_trigger.parent_id
            JOIN ' + @QuotedDestinationDb + N'.sys.schemas AS destination_schema
              ON destination_schema.schema_id = destination_table.schema_id
            WHERE destination_trigger.parent_class = 1
              AND destination_trigger.is_disabled = 0
            ORDER BY destination_schema.name, destination_table.name, destination_trigger.name;

            INSERT #Script (SqlStatement)
            SELECT N''    ALTER TABLE '' + QUOTENAME(@DestinationDb) + N''.'' +
                   QUOTENAME(destination_schema.name) + N''.'' + QUOTENAME(destination_table.name) +
                   CASE WHEN foreign_key.is_not_trusted = 0 THEN N'' WITH CHECK CHECK CONSTRAINT '' ELSE N'' CHECK CONSTRAINT '' END +
                   QUOTENAME(foreign_key.name) + N'';''
            FROM ' + @QuotedDestinationDb + N'.sys.foreign_keys AS foreign_key
            JOIN ' + @QuotedDestinationDb + N'.sys.tables AS destination_table
              ON destination_table.object_id = foreign_key.parent_object_id
            JOIN ' + @QuotedDestinationDb + N'.sys.schemas AS destination_schema
              ON destination_schema.schema_id = destination_table.schema_id
            WHERE foreign_key.is_disabled = 0
            ORDER BY destination_schema.name, destination_table.name, foreign_key.name;';

        EXEC sys.sp_executesql
            @MetadataSql,
            N'@DestinationDb sysname',
            @DestinationDb = @DestinationDb;

        INSERT #Script (SqlStatement)
        VALUES
            (N'    COMMIT TRANSACTION;'),
            (N'END TRY'),
            (N'BEGIN CATCH'),
            (N'    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;'),
            (N'    THROW;'),
            (N'END CATCH;');

        IF @ExecSQL = 1
        BEGIN
            DECLARE @GeneratedSql nvarchar(max);

            SELECT @GeneratedSql = STRING_AGG(CONVERT(nvarchar(max), SqlStatement), CHAR(13) + CHAR(10))
                WITHIN GROUP (ORDER BY StepId)
            FROM #Script;

            EXEC sys.sp_executesql @GeneratedSql;
        END
        ELSE
        BEGIN
            SELECT StepId, SqlStatement
            FROM #Script
            ORDER BY StepId;

            SELECT Severity, IssueCode, SourceObject, DestinationObject, Detail
            FROM #Issue
            ORDER BY Severity DESC, SourceObject, DestinationObject, IssueCode;
        END;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        THROW;
    END CATCH;
END;
