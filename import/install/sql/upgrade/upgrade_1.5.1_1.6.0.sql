-- Rules which cannot be checked (SQL error) are returned with the error, instead of being considered as respected
-- The returned table has a new column "error": the function must be dropped first
DROP FUNCTION IF EXISTS lizmap_import_module.import_csv_check_validity(text, text, text, text, text, text, text);
CREATE FUNCTION lizmap_import_module.import_csv_check_validity(
    _temporary_table text,
    _target_schema text,
    _target_table text,
    _lizmap_repository text,
    _lizmap_project text,
    _criteria_type text,
    _unique_id_field text
)
RETURNS TABLE (
    id_criteria text,
    code text,
    label text,
    description text,
    condition text,
    nb_lines integer,
    ids text[],
    error text
) AS
$BODY$
DECLARE var_id_criteria INTEGER;
DECLARE var_code TEXT;
DECLARE var_label TEXT;
DECLARE var_description TEXT;
DECLARE var_condition TEXT;
DECLARE var_join_table TEXT;
DECLARE sql_template TEXT;
DECLARE sql_text TEXT;
DECLARE rec record;

BEGIN

    -- Create temporary table to store the results
    CREATE TEMPORARY TABLE temp_results (
        id_criteria text,
        code text,
        label text,
        description text,
        condition text,
        nb_lines integer,
        ids text[],
        error text
    ) ON COMMIT DROP
    ;

    -- Get

    -- Loop for each criteria
    FOR var_id_criteria, var_code, var_label, var_description, var_condition, var_join_table IN
        SELECT c.id AS id_criteria, c.code, c.label, c.description, c.condition, c.join_table
        FROM lizmap_import_module.import_csv_field_rules AS c
        WHERE criteria_type = _criteria_type
        AND target_table_schema = _target_schema::text
        AND target_table_name = _target_table::text
        AND (lizmap_repository = _lizmap_repository::text OR lizmap_repository IS NULL)
        AND (lizmap_project = _lizmap_project::text OR lizmap_project IS NULL)
        ORDER BY c.id

    LOOP
        BEGIN
            sql_template := '
            INSERT INTO temp_results
            SELECT
                %s AS id_criteria, %s AS code,
                %s AS label, %s AS description,
                %s AS condition,
                count(o."%s") AS nb_lines,
                array_agg(o."%s") AS ids,
                NULL AS error
            FROM "%s"."%s" AS o
            ';
            sql_text := format(
                sql_template,
                var_id_criteria, quote_literal(var_code),
                quote_literal(var_label), quote_nullable(var_description),
                quote_literal(var_condition),
                _unique_id_field,
                _unique_id_field,
                _target_schema,
                _temporary_table
            );

            -- optionally add the JOIN clause
            IF var_join_table IS NOT NULL THEN
                sql_template := '
                , %s AS t
                ';
                sql_text := sql_text || format(
                    sql_template,
                    var_join_table
                );
            END IF;

            -- Condition du critère
            sql_template :=  '
            WHERE True
            -- condition
            AND NOT (
                %s
            )
            ';
            sql_text := sql_text || format(sql_template, var_condition);

            -- On récupère les données
            EXECUTE sql_text;
        EXCEPTION WHEN others THEN
            RAISE NOTICE '%', concat(var_code, ': ' , var_label, '. Description: ', var_description);
            RAISE NOTICE '%', SQLERRM;
            -- Log SQL
            RAISE NOTICE '%' , sql_text;
            -- The rule cannot be checked: return it with the SQL error,
            -- so that the import is refused instead of considering the rule as respected
            INSERT INTO temp_results
            VALUES (
                var_id_criteria, var_code, var_label, var_description, var_condition,
                NULL, NULL, SQLERRM
            );
        END;

    END LOOP;

    RETURN QUERY SELECT * FROM temp_results;

END
$BODY$
LANGUAGE plpgsql VOLATILE
COST 100
;

COMMENT ON FUNCTION lizmap_import_module.import_csv_check_validity(text, text, text, text, text, text, text)
IS 'Check the validity of the source data against the rules from the table import_csv_field_rules.

It returns one line per rule not respected, with the number and the ids of the lines concerned.
A rule which cannot be checked (SQL error in its condition) is returned with the SQL error in the column "error".'
;

-- Do not return 0 duplicate when the check fails
CREATE OR REPLACE FUNCTION lizmap_import_module.import_csv_check_duplicates(
    _temporary_table text,
    _target_schema text,
    _target_table text,
    _duplicate_check_fields text[],
    _unique_id_field text
) RETURNS TABLE (
    duplicate_count integer,
    duplicate_ids text
) AS
$BODY$
DECLARE
    _geometry_columns_record record;
    _target_table_pkeys json;
    _var_csv_field text;
    sql_template TEXT;
    sql_text TEXT;
BEGIN

    -- Get target table SRID (projection id)
    SELECT srid, f_geometry_column
    INTO _geometry_columns_record
    FROM geometry_columns
    WHERE f_table_schema = _target_schema AND f_table_name = _target_table
    ;

    -- Get target table primary key
    _target_table_pkeys = lizmap_import_module.import_csv_get_primary_keys(
        concat('"', _target_schema, '"."', _target_table, '"')
    );

    -- Get the lines already in the target table
    sql_template := '
    WITH source AS (
        SELECT DISTINCT t.%1$s AS ids
        FROM "%2$s"."%3$s" AS t
        INNER JOIN "%4$s"."%5$s" AS o
        ON (
            TRUE
    ';
    sql_text = format(sql_template,
        quote_ident(_unique_id_field),
        _target_schema,
        _temporary_table,
        _target_schema,
        _target_table
    );

    -- Add equality checks to search for duplicates
    FOR _var_csv_field IN
        SELECT field FROM unnest(_duplicate_check_fields) AS field
    LOOP
        sql_template = $$
            AND Coalesce(t."%1$s"::text, '') = Coalesce(o."%1$s"::text, '')
        $$;
        sql_text = sql_text || format(sql_template,
            _var_csv_field
        );
    END LOOP;

    sql_template = $$
        )
        WHERE o.%1$s IS NOT NULL
    $$;
    sql_text = sql_text || format(sql_template,
        quote_ident(_target_table_pkeys->0->>'field_name')
    );

    -- Count results
    sql_text =  sql_text || $$
        )
        SELECT
            count(ids)::integer AS duplicate_count,
            string_agg(ids::text, ', ' ORDER BY ids) AS duplicate_ids
        FROM source
    $$;

    RAISE NOTICE '%', sql_text;

    BEGIN
        -- On récupère les données
        RETURN QUERY EXECUTE sql_text;
    EXCEPTION WHEN others THEN
        RAISE NOTICE '%', SQLERRM;
        RAISE NOTICE '%' , sql_text;
        -- Raise the error: returning 0 duplicate would allow the import of duplicated data
        RAISE;
    END;

END
$BODY$
LANGUAGE plpgsql VOLATILE
COST 100
;

COMMENT ON FUNCTION lizmap_import_module.import_csv_check_duplicates(text, text, text, text[], text)
IS 'Check for duplicated data between the CSV source data and the target tables.
It uses the configuration stored in the column "duplicate_check_fields" of the table "import_csv_destination_tables"'
;
