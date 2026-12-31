class AddCanWriteToApiKeys < ActiveRecord::Migration[8.1]
  def change
    add_column :api_keys, :can_write, :boolean, null: false, default: false
  end
end
