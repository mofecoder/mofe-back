# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_13_000000) do
  create_table "__diesel_schema_migrations", primary_key: "version", id: { type: :string, limit: 50 }, charset: "utf8mb3", force: :cascade do |t|
    t.timestamp "run_on", default: -> { "CURRENT_TIMESTAMP" }, null: false
  end

  create_table "active_storage_attachments", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "clarifications", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "contest_id", null: false
    t.bigint "problem_id"
    t.bigint "user_id", null: false
    t.text "question", null: false
    t.string "answer"
    t.boolean "publish", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.string "kind", default: "question", null: false
    t.index ["contest_id"], name: "index_clarifications_on_contest_id"
    t.index ["problem_id"], name: "index_clarifications_on_problem_id"
    t.index ["user_id"], name: "index_clarifications_on_user_id"
  end

  create_table "code_tests", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "contest_id"
    t.bigint "user_id", null: false
    t.string "path", null: false
    t.string "status", limit: 16, null: false
    t.string "lang", null: false
    t.text "standard_in", size: :medium
    t.text "standard_out", size: :medium
    t.text "standard_error", size: :medium
    t.bigint "stdout_size"
    t.bigint "stderr_size"
    t.text "compile_error"
    t.integer "exit_code"
    t.integer "execution_time"
    t.integer "execution_memory"
    t.string "judge_token", limit: 26
    t.string "judge_worker", limit: 64
    t.datetime "lease_until"
    t.integer "judge_attempts", limit: 1, default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "source_size"
    t.index ["contest_id"], name: "index_code_tests_on_contest_id"
    t.index ["judge_token"], name: "index_code_tests_on_judge_token", unique: true
    t.index ["lease_until"], name: "index_code_tests_on_lease_until"
    t.index ["status", "created_at"], name: "index_code_tests_on_status_and_created_at"
    t.index ["user_id"], name: "index_code_tests_on_user_id"
  end

  create_table "contest_admins", charset: "utf8mb3", force: :cascade do |t|
    t.bigint "contest_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.index ["contest_id"], name: "index_contest_admins_on_contest_id"
    t.index ["user_id"], name: "index_contest_admins_on_user_id"
  end

  create_table "contest_application_admins", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "contest_application_id", null: false
    t.bigint "user_id", null: false
    t.datetime "deleted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contest_application_id", "user_id"], name: "index_contest_application_admins_on_application_and_user", unique: true
    t.index ["contest_application_id"], name: "index_contest_application_admins_on_contest_application_id"
    t.index ["user_id"], name: "index_contest_application_admins_on_user_id"
  end

  create_table "contest_applications", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.string "description", limit: 4096
    t.string "kind", default: "normal", null: false
    t.integer "standings_mode", default: 1, null: false
    t.integer "penalty_time", default: 0, null: false
    t.datetime "start_at", null: false
    t.datetime "end_at", null: false
    t.text "message"
    t.string "status", default: "pending", null: false
    t.bigint "reviewer_id"
    t.datetime "reviewed_at"
    t.text "review_comment"
    t.bigint "contest_id"
    t.datetime "deleted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contest_id"], name: "index_contest_applications_on_contest_id"
    t.index ["reviewer_id"], name: "index_contest_applications_on_reviewer_id"
    t.index ["status"], name: "index_contest_applications_on_status"
    t.index ["user_id"], name: "index_contest_applications_on_user_id"
  end

  create_table "contests", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "slug", null: false
    t.string "name", null: false
    t.string "description", limit: 4096
    t.string "kind", default: "normal", null: false
    t.boolean "allow_open_registration", default: false
    t.string "closed_password"
    t.boolean "allow_team_registration", default: false
    t.integer "standings_mode", default: 1, null: false
    t.integer "penalty_time", default: 0, null: false
    t.datetime "start_at", null: false
    t.datetime "end_at", null: false
    t.boolean "permanent", default: false, null: false
    t.string "editorial_url"
    t.boolean "official_mode", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.integer "freeze_minutes"
    t.datetime "unfreeze_at"
    t.index ["slug"], name: "index_contests_on_slug", unique: true
  end

  create_table "judge_workers", id: { type: :string, limit: 64 }, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "hostname", null: false
    t.string "image_tag", null: false
    t.string "cpu_model"
    t.integer "slots", null: false
    t.integer "bench_ms"
    t.boolean "accepting", default: true, null: false
    t.datetime "started_at", null: false
    t.datetime "heartbeat_at", null: false
  end

  create_table "posts", charset: "utf8mb3", force: :cascade do |t|
    t.string "title", null: false
    t.text "content", null: false
    t.string "public_status", default: "private"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
  end

  create_table "problems", charset: "utf8mb3", force: :cascade do |t|
    t.string "slug"
    t.string "name"
    t.bigint "contest_id"
    t.bigint "writer_user_id", default: 1, null: false
    t.string "position", limit: 4
    t.string "uuid"
    t.string "difficulty", limit: 16, null: false
    t.integer "execution_time_limit", default: 2000, null: false
    t.integer "submission_limit_1", default: 5, null: false
    t.integer "submission_limit_2", default: 60, null: false
    t.string "statement", limit: 4096, null: false
    t.string "constraints", limit: 2048, null: false
    t.string "partial_scores", limit: 4096
    t.string "input_format", limit: 1024, null: false
    t.string "output_format", limit: 1024, null: false
    t.string "checker_path"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.boolean "tle_knockout"
    t.string "judge_type", default: "batch", null: false
    t.string "interactor_path"
    t.text "editorial"
    t.integer "execution_memory_limit", default: 1024, null: false
    t.index ["contest_id"], name: "index_problems_on_contest_id"
    t.index ["slug"], name: "index_problems_on_slug", unique: true
    t.index ["writer_user_id"], name: "index_problems_on_writer_user_id"
  end

  create_table "registrations", charset: "utf8mb3", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "contest_id", null: false
    t.boolean "open_registration", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.index ["contest_id"], name: "index_registrations_on_contest_id"
    t.index ["user_id"], name: "index_registrations_on_user_id"
  end

  create_table "solid_cache_entries", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.binary "key", limit: 1024, null: false
    t.binary "value", size: :long, null: false
    t.datetime "created_at", null: false
    t.bigint "key_hash", null: false
    t.integer "byte_size", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "standings_bans", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "contest_id", null: false
    t.bigint "user_id", null: false
    t.bigint "created_by_id", null: false
    t.datetime "deleted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contest_id", "user_id"], name: "index_standings_bans_on_contest_id_and_user_id", unique: true
    t.index ["created_by_id"], name: "index_standings_bans_on_created_by_id"
    t.index ["user_id"], name: "index_standings_bans_on_user_id"
  end

  create_table "submissions", charset: "utf8mb3", force: :cascade do |t|
    t.integer "user_id", null: false
    t.bigint "problem_id", null: false
    t.string "path", null: false
    t.string "status", limit: 16, null: false
    t.integer "point"
    t.integer "execution_time"
    t.integer "execution_memory"
    t.text "compile_error"
    t.string "lang", null: false
    t.boolean "public", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.string "judge_token", limit: 26
    t.string "judge_worker", limit: 64
    t.datetime "lease_until"
    t.integer "judge_attempts", limit: 1, default: 0, null: false
    t.string "output_capture", limit: 16
    t.boolean "tle_knockout", default: false, null: false
    t.index ["created_at"], name: "index_submissions_on_created_at"
    t.index ["judge_token"], name: "index_submissions_on_judge_token", unique: true
    t.index ["lease_until"], name: "index_submissions_on_lease_until"
    t.index ["problem_id", "created_at"], name: "index_submissions_on_problem_id_and_created_at"
    t.index ["problem_id"], name: "index_submissions_on_problem_id"
    t.index ["status", "updated_at"], name: "index_submissions_on_status_and_updated_at"
    t.index ["user_id"], name: "index_submissions_on_user_id"
  end

  create_table "team_registration_users", charset: "utf8mb3", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "team_registration_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.index ["team_registration_id"], name: "index_team_registration_users_on_team_registration_id"
    t.index ["user_id", "team_registration_id"], name: "index_team_registration_users_on_ids", unique: true
    t.index ["user_id"], name: "index_team_registration_users_on_user_id"
  end

  create_table "team_registrations", charset: "utf8mb3", force: :cascade do |t|
    t.bigint "contest_id", null: false
    t.string "name"
    t.string "passphrase"
    t.boolean "open_registration", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.index ["contest_id"], name: "index_team_registrations_on_contest_id"
  end

  create_table "testcase_results", charset: "utf8mb3", force: :cascade do |t|
    t.bigint "submission_id", null: false
    t.bigint "testcase_id", null: false
    t.string "status", limit: 16, null: false
    t.bigint "score"
    t.integer "execution_time", null: false
    t.integer "execution_memory", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.text "outputs"
    t.index ["submission_id"], name: "index_testcase_results_on_submission_id"
    t.index ["testcase_id"], name: "index_testcase_results_on_testcase_id"
  end

  create_table "testcase_sets", charset: "utf8mb3", force: :cascade do |t|
    t.bigint "problem_id", null: false
    t.string "name", null: false
    t.integer "points", null: false
    t.integer "aggregate_type", default: 0, null: false
    t.boolean "is_sample", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.index ["problem_id"], name: "index_testcase_sets_on_problem_id"
  end

  create_table "testcase_testcase_sets", charset: "utf8mb3", force: :cascade do |t|
    t.bigint "testcase_id", null: false
    t.bigint "testcase_set_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.index ["testcase_id"], name: "index_testcase_testcase_sets_on_testcase_id"
    t.index ["testcase_set_id"], name: "index_testcase_testcase_sets_on_testcase_set_id"
  end

  create_table "testcases", charset: "utf8mb3", force: :cascade do |t|
    t.bigint "problem_id", default: 1, null: false
    t.string "name"
    t.text "input", size: :long
    t.text "output", size: :long
    t.string "explanation", limit: 2048
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.index ["problem_id"], name: "index_testcases_on_problem_id"
  end

  create_table "tester_relations", charset: "utf8mb3", force: :cascade do |t|
    t.bigint "problem_id", null: false
    t.bigint "tester_user_id", null: false
    t.boolean "approved", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.index ["problem_id"], name: "index_tester_relations_on_problem_id"
    t.index ["tester_user_id"], name: "index_tester_relations_on_tester_user_id"
  end

  create_table "uploads", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "status", default: "pending", null: false
    t.datetime "deleted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "created_at"], name: "index_uploads_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_uploads_on_user_id"
  end

  create_table "users", charset: "utf8mb3", force: :cascade do |t|
    t.string "provider", default: "email", null: false
    t.string "uid", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.boolean "allow_password_change", default: false
    t.datetime "remember_created_at"
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at"
    t.datetime "last_sign_in_at"
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "confirmation_sent_at"
    t.string "unconfirmed_email"
    t.string "role", default: "member", null: false
    t.string "name"
    t.string "atcoder_id", limit: 16
    t.integer "atcoder_rating"
    t.string "writer_request_code"
    t.string "email"
    t.text "tokens"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["name"], name: "index_users_on_name", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["uid", "provider"], name: "index_users_on_uid_and_provider", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "contest_admins", "contests"
  add_foreign_key "contest_admins", "users"
  add_foreign_key "contest_application_admins", "contest_applications"
  add_foreign_key "contest_application_admins", "users"
  add_foreign_key "contest_applications", "contests"
  add_foreign_key "contest_applications", "users"
  add_foreign_key "contest_applications", "users", column: "reviewer_id"
  add_foreign_key "problems", "contests"
  add_foreign_key "problems", "users", column: "writer_user_id"
  add_foreign_key "standings_bans", "contests"
  add_foreign_key "standings_bans", "users"
  add_foreign_key "standings_bans", "users", column: "created_by_id"
  add_foreign_key "submissions", "problems"
  add_foreign_key "team_registration_users", "team_registrations"
  add_foreign_key "team_registration_users", "users"
  add_foreign_key "team_registrations", "contests"
  add_foreign_key "testcase_sets", "problems"
  add_foreign_key "testcase_testcase_sets", "testcase_sets"
  add_foreign_key "testcase_testcase_sets", "testcases"
  add_foreign_key "testcases", "problems"
  add_foreign_key "tester_relations", "problems"
  add_foreign_key "tester_relations", "users", column: "tester_user_id"
  add_foreign_key "uploads", "users"

  create_view "all_registrations", sql_definition: <<-SQL
      select `registrations`.`id` AS `id`,`registrations`.`contest_id` AS `contest_id`,`registrations`.`open_registration` AS `open_registration`,`registrations`.`created_at` AS `created_at`,`registrations`.`updated_at` AS `updated_at`,`registrations`.`deleted_at` AS `deleted_at`,'individual' AS `type` from `registrations` union select `team_registrations`.`id` AS `id`,`team_registrations`.`contest_id` AS `contest_id`,`team_registrations`.`open_registration` AS `open_registration`,`team_registrations`.`created_at` AS `created_at`,`team_registrations`.`updated_at` AS `updated_at`,`team_registrations`.`deleted_at` AS `deleted_at`,'team' AS `type` from `team_registrations`
  SQL
end
