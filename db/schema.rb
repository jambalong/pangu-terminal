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

ActiveRecord::Schema[8.1].define(version: 2026_12_31_100000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "api_keys", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_used_at"
    t.string "name", null: false
    t.string "token", null: false, comment: "SHA-256 digest of the raw token"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.boolean "can_write", default: false, null: false
    t.index ["token"], name: "index_api_keys_on_token", unique: true
    t.index ["user_id"], name: "index_api_keys_on_user_id"
  end

  create_table "drop_rates", force: :cascade do |t|
    t.decimal "avg_quantity", precision: 8, scale: 3, null: false
    t.datetime "created_at", null: false
    t.string "material_type", null: false
    t.integer "rarity", null: false
    t.integer "sol3_phase", null: false
    t.bigint "source_id", null: false
    t.datetime "updated_at", null: false
    t.index ["source_id", "sol3_phase", "rarity", "material_type"], name: "index_drop_rates_uniqueness", unique: true
    t.index ["source_id"], name: "index_drop_rates_on_source_id"
  end

  create_table "forte_node_costs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "material_type", null: false
    t.string "node_identifier", null: false
    t.integer "quantity", default: 0, null: false
    t.integer "rarity", default: 1, null: false
    t.datetime "updated_at", null: false
    t.index ["node_identifier", "material_type", "rarity"], name: "idx_on_node_identifier_material_type_rarity_358d94ea80", unique: true
  end

  create_table "identities", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "provider", null: false
    t.string "uid", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["provider", "uid"], name: "index_identities_on_provider_and_uid", unique: true
    t.index ["user_id", "provider"], name: "index_identities_on_user_id_and_provider", unique: true
    t.index ["user_id"], name: "index_identities_on_user_id"
  end

  create_table "inventory_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "material_id", null: false
    t.integer "quantity", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.string "guest_token"
    t.index ["guest_token", "material_id"], name: "index_inventory_items_on_guest_token_and_material_id", unique: true
    t.index ["material_id"], name: "index_inventory_items_on_material_id"
    t.index ["user_id", "material_id"], name: "index_inventory_items_on_user_id_and_material_id", unique: true
    t.index ["user_id"], name: "index_inventory_items_on_user_id"
    t.check_constraint "num_nonnulls(user_id, guest_token) = 1", name: "inventory_items_one_owner"
  end

  create_table "material_sources", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "material_id", null: false
    t.bigint "source_id", null: false
    t.datetime "updated_at", null: false
    t.index ["material_id", "source_id"], name: "index_material_sources_on_material_id_and_source_id", unique: true
    t.index ["material_id"], name: "index_material_sources_on_material_id"
    t.index ["source_id"], name: "index_material_sources_on_source_id"
  end

  create_table "materials", force: :cascade do |t|
    t.string "category", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.integer "exp_value", default: 0, null: false
    t.string "image_url"
    t.string "item_group_id"
    t.string "material_type", null: false
    t.string "name", null: false
    t.integer "rarity", default: 1, null: false
    t.datetime "updated_at", null: false
    t.index ["item_group_id"], name: "index_materials_on_item_group_id"
  end

  create_table "plans", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "guest_token"
    t.jsonb "plan_data", default: {}, null: false
    t.integer "subject_id", null: false
    t.string "subject_type", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.integer "position"
    t.string "share_token"
    t.index ["guest_token"], name: "index_plans_on_guest_token"
    t.index ["share_token"], name: "index_plans_on_share_token", unique: true
    t.index ["subject_id", "subject_type"], name: "index_plans_on_subject_id_and_subject_type"
    t.index ["user_id", "position"], name: "index_plans_on_user_id_and_position"
    t.index ["user_id", "subject_type", "subject_id"], name: "index_plans_on_user_id_and_subject_type_and_subject_id", unique: true
    t.index ["user_id"], name: "index_plans_on_user_id"
  end

  create_table "resonator_ascension_costs", force: :cascade do |t|
    t.integer "ascension_rank", null: false
    t.datetime "created_at", null: false
    t.string "material_type", null: false
    t.integer "quantity", default: 0, null: false
    t.integer "rarity", default: 1, null: false
    t.datetime "updated_at", null: false
  end

  create_table "resonator_level_costs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "credit_cost", default: 0, null: false
    t.integer "exp_required", default: 0, null: false
    t.integer "level", null: false
    t.datetime "updated_at", null: false
  end

  create_table "resonator_material_maps", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "material_id", null: false
    t.string "material_type", null: false
    t.integer "rarity", default: 1, null: false
    t.bigint "resonator_id", null: false
    t.datetime "updated_at", null: false
    t.index ["material_id", "material_type", "resonator_id"], name: "idx_on_material_id_material_type_resonator_id_362cbda0a3", unique: true
    t.index ["material_id"], name: "index_resonator_material_maps_on_material_id"
    t.index ["resonator_id"], name: "index_resonator_material_maps_on_resonator_id"
  end

  create_table "resonators", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "element", null: false
    t.jsonb "forte_icons", default: {}
    t.string "image_url"
    t.string "name", null: false
    t.integer "rarity", default: 4, null: false
    t.datetime "updated_at", null: false
    t.string "weapon_type", null: false
    t.string "region", default: "base", null: false
    t.index ["name"], name: "index_resonators_on_name", unique: true
  end

  create_table "rover_ascension_costs", force: :cascade do |t|
    t.integer "ascension_rank", null: false
    t.datetime "created_at", null: false
    t.string "material_type", null: false
    t.integer "quantity", default: 0, null: false
    t.integer "rarity", default: 1, null: false
    t.datetime "updated_at", null: false
  end

  create_table "skill_costs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "level", null: false
    t.string "material_type", null: false
    t.integer "quantity", default: 0, null: false
    t.integer "rarity", default: 1, null: false
    t.datetime "updated_at", null: false
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.bigint "channel_hash", null: false
    t.datetime "created_at", null: false
    t.binary "payload", null: false
    t.index ["channel"], name: "index_solid_cable_messages_on_channel"
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.integer "byte_size", null: false
    t.datetime "created_at", null: false
    t.binary "key", null: false
    t.bigint "key_hash", null: false
    t.binary "value", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name", null: false
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "sources", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "location", null: false
    t.string "name", null: false
    t.string "region", null: false
    t.string "source_type", null: false
    t.datetime "updated_at", null: false
    t.integer "waveplate_cost", null: false
    t.index ["name"], name: "index_sources_on_name", unique: true
    t.index ["region"], name: "index_sources_on_region"
    t.index ["source_type"], name: "index_sources_on_source_type"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email"
    t.string "encrypted_password", default: "", null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.integer "sol3_phase"
    t.datetime "updated_at", null: false
    t.string "display_name"
    t.integer "session_version", default: 0, null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  create_table "weapon_ascension_costs", force: :cascade do |t|
    t.integer "ascension_rank", null: false
    t.datetime "created_at", null: false
    t.string "material_type", null: false
    t.integer "quantity", default: 0, null: false
    t.integer "rarity", default: 1, null: false
    t.datetime "updated_at", null: false
    t.integer "weapon_rarity", default: 4, null: false
  end

  create_table "weapon_level_costs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "credit_cost", default: 0, null: false
    t.integer "exp_required", default: 0, null: false
    t.integer "level", null: false
    t.datetime "updated_at", null: false
    t.integer "weapon_rarity", default: 4, null: false
  end

  create_table "weapon_material_maps", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "material_id", null: false
    t.string "material_type", null: false
    t.integer "rarity", default: 1, null: false
    t.datetime "updated_at", null: false
    t.bigint "weapon_id", null: false
    t.index ["material_id", "material_type", "weapon_id"], name: "idx_on_material_id_material_type_weapon_id_1a012c095f", unique: true
    t.index ["material_id"], name: "index_weapon_material_maps_on_material_id"
    t.index ["weapon_id"], name: "index_weapon_material_maps_on_weapon_id"
  end

  create_table "weapon_type_materials", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "material_id", null: false
    t.string "material_type", null: false
    t.integer "rarity", default: 1, null: false
    t.string "region"
    t.datetime "updated_at", null: false
    t.string "weapon_type", null: false
    t.index ["material_id"], name: "index_weapon_type_materials_on_material_id"
  end

  create_table "weapons", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "image_url"
    t.string "name", null: false
    t.integer "rarity", default: 1, null: false
    t.datetime "updated_at", null: false
    t.string "weapon_type", null: false
    t.string "region", default: "base", null: false
    t.index ["name"], name: "index_weapons_on_name", unique: true
  end

  add_foreign_key "api_keys", "users"
  add_foreign_key "drop_rates", "sources"
  add_foreign_key "identities", "users"
  add_foreign_key "inventory_items", "materials"
  add_foreign_key "inventory_items", "users"
  add_foreign_key "material_sources", "materials"
  add_foreign_key "material_sources", "sources"
  add_foreign_key "plans", "users"
  add_foreign_key "resonator_material_maps", "materials"
  add_foreign_key "resonator_material_maps", "resonators"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "weapon_material_maps", "materials"
  add_foreign_key "weapon_material_maps", "weapons"
  add_foreign_key "weapon_type_materials", "materials"
end
