# frozen_string_literal: true

class BackfillSolvedCategorySettingsFromCustomFields < ActiveRecord::Migration[8.1]
  # 20 years in hours (matches DiscourseSolved::MAX_AUTO_CLOSE_HOURS without referencing app code).
  MAX_AUTO_CLOSE_HOURS = 175_316

  def up
    # Reconcile legacy category_custom_fields written by old processes during a
    # rolling deploy after the pre-deploy migration ran. Applies the same
    # per-field semantics as the pre-deploy migration, updating existing rows
    # only when the newest legacy custom field row is newer than the setting.
    # Running processes that already cached a reconciled category keep the old
    # values until the next settings save or restart.
    execute <<~SQL
      INSERT INTO discourse_solved_category_settings (
        category_id,
        enable_accepted_answers,
        notify_on_staff_accept_solved,
        empty_box_on_unsolved,
        shared_issues_enabled,
        auto_close_hours,
        created_at,
        updated_at
      )
      SELECT
        ccf.category_id,
        COALESCE(
          BOOL_OR(ccf.value = 'true') FILTER (WHERE ccf.name = 'enable_accepted_answers'),
          FALSE
        ) AS enable_accepted_answers,
        (
          COUNT(*) FILTER (WHERE ccf.name = 'notify_on_staff_accept_solved') = 1
          AND COALESCE(
            BOOL_OR(ccf.value = 'true') FILTER (WHERE ccf.name = 'notify_on_staff_accept_solved'),
            FALSE
          )
        ) AS notify_on_staff_accept_solved,
        (
          COUNT(*) FILTER (WHERE ccf.name = 'empty_box_on_unsolved') = 1
          AND COALESCE(
            BOOL_OR(ccf.value = 'true') FILTER (WHERE ccf.name = 'empty_box_on_unsolved'),
            FALSE
          )
        ) AS empty_box_on_unsolved,
        NOT (
          COUNT(*) FILTER (WHERE ccf.name = 'enable_shared_issues') = 1
          AND COALESCE(
            BOOL_OR(ccf.value = 'false') FILTER (WHERE ccf.name = 'enable_shared_issues'),
            FALSE
          )
        ) AS shared_issues_enabled,
        COALESCE(
          (
            ARRAY_AGG(
              CASE
                WHEN ccf.value ~ '^\\s*\\+?\\d+' THEN
                  CASE
                    WHEN LENGTH(SUBSTRING(ccf.value FROM '^\\s*\\+?0*(\\d+)')) > 6 THEN #{MAX_AUTO_CLOSE_HOURS}
                    ELSE LEAST(SUBSTRING(ccf.value FROM '^\\s*\\+?0*(\\d+)')::integer, #{MAX_AUTO_CLOSE_HOURS})
                  END
                ELSE 0
              END
              ORDER BY ccf.id DESC
            ) FILTER (WHERE ccf.name = 'solved_topics_auto_close_hours')
          )[1],
          0
        ) AS auto_close_hours,
        LEAST(NOW(), MAX(ccf.updated_at)) AS created_at,
        MAX(ccf.updated_at) AS updated_at
      FROM category_custom_fields ccf
      INNER JOIN categories c ON c.id = ccf.category_id
      WHERE ccf.name IN (
        'enable_accepted_answers',
        'notify_on_staff_accept_solved',
        'empty_box_on_unsolved',
        'enable_shared_issues',
        'solved_topics_auto_close_hours'
      )
      GROUP BY ccf.category_id
      ON CONFLICT (category_id) DO UPDATE
      SET
        enable_accepted_answers = EXCLUDED.enable_accepted_answers,
        notify_on_staff_accept_solved = EXCLUDED.notify_on_staff_accept_solved,
        empty_box_on_unsolved = EXCLUDED.empty_box_on_unsolved,
        shared_issues_enabled = EXCLUDED.shared_issues_enabled,
        auto_close_hours = EXCLUDED.auto_close_hours,
        updated_at = GREATEST(NOW(), EXCLUDED.updated_at)
      WHERE EXCLUDED.updated_at > discourse_solved_category_settings.updated_at
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
