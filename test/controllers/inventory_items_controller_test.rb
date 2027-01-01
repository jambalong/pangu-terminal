require "test_helper"

class InventoryItemsControllerIndexTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "inventory_index@example.com", password: "password123")
  end

  test "a guest sees every material, their own numbers and the backup note" do
    @user.inventory_item_for(Material.find_by!(name: "Shell Credit")).update!(quantity: 777_123)
    cookies[:guest_token] = "guest-inventory"
    Guest.new(token: "guest-inventory").save_inventory(Material.find_by!(name: "Cadence Seed").id => 41)
    get inventory_items_path

    assert_response :ok
    assert_select ".item-name", count: Material.count
    assert_select ".inventory-hint", text: /Clearing your cookies loses it/
    assert_no_match "777", css_select("#inventory_item_material_#{Material.find_by!(name: "Shell Credit").id}").to_s
    assert_match "41", css_select("#inventory_item_material_#{Material.find_by!(name: "Cadence Seed").id}").to_s
  end

  test "filters by name and category without caring about case" do
    sign_in @user
    get inventory_items_path(query: "shell cred")
    assert_equal [ "Shell Credit" ], css_select(".item-name").map { |name| name.text.strip }

    category = Material.find_by!(name: "Cadence Seed").category
    get inventory_items_path(category: category)
    assert_select ".item-name", count: Material.where(category: category).count
  end

  test "authenticated user can access index" do
    sign_in @user
    get inventory_items_path
    assert_response :ok
  end

  test "filters inventory by plan when plan_id param is present" do
    weapon = Weapon.find_by!(name: "Kumokiri")
    plan = Plan.create!(
      user: @user,
      subject: weapon,
      plan_data: { "input" => {}, "output" => {} }
    )

    sign_in @user
    get inventory_items_path(plan_id: plan.id)
    assert_response :ok
  end

  test "filters inventory by search query" do
    sign_in @user
    get inventory_items_path(query: "Cadence")
    assert_response :ok
  end

  test "filters inventory by category" do
    sign_in @user
    get inventory_items_path(category: "Weapon and Skill Material")
    assert_response :ok
  end

  test "shows a start-with-what-you-own hint while nothing is owned" do
    sign_in @user
    get inventory_items_path

    assert_select ".inventory-hint", text: /Start with what you own/
  end

  test "hides the hint once something is owned" do
    sign_in @user
    @user.inventory_item_for(Material.find_by!(name: "Shell Credit")).update!(quantity: 10)
    get inventory_items_path

    assert_select ".inventory-hint", count: 0
  end

  test "lists materials added to the game after the account was created" do
    @user.send(:initialize_inventory)
    owned = @user.inventory_item_for(Material.find_by!(name: "Shell Credit"))
    owned.update!(quantity: 10)
    added_later = Material.find_by!(name: "Rain-Etched Stone")
    @user.inventory_items.where(material: added_later).delete_all

    sign_in @user
    2.times { get inventory_items_path }

    assert_select ".item-name", text: "Rain-Etched Stone", count: 1
    assert_select ".item-name", count: Material.count
    assert_equal 10, owned.reload.quantity
  end
end

class InventoryItemsControllerEditTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "inventory_edit@example.com", password: "password123")
    @other_user = User.create!(email: "inventory_edit_other@example.com", password: "password123")
    @material = Material.find_by!(name: "Cadence Seed")
    @inventory_item = @user.inventory_item_for(@material)
  end

  test "owner can access edit" do
    sign_in @user
    get edit_inventory_item_path(@inventory_item)
    assert_response :ok
  end

  test "the form shows your own quantity, never another account's" do
    @inventory_item.update!(quantity: 777)
    sign_in @other_user
    get edit_inventory_item_path(@inventory_item)

    assert_response :ok
    assert_no_match "777", response.body
  end

  test "an unknown material or an old numeric address gets 404" do
    sign_in @user
    [ "no_such_material", @inventory_item.id.to_s ].each do |id|
      get edit_inventory_item_path(id)
      assert_response :not_found
    end
  end
end

class InventoryItemsControllerUpdateTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "inventory_update@example.com", password: "password123")
    @other_user = User.create!(email: "inventory_update_other@example.com", password: "password123")
    @material = Material.find_by!(name: "Cadence Seed")

    sign_in @user
    @inventory_item = @user.inventory_item_for(@material)
  end

  test "updates inventory item quantity" do
    sign_in @user
    patch inventory_item_path(@inventory_item),
      params: { inventory_item: { quantity: 47 } },
      headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_equal 47, @inventory_item.reload.quantity
  end

  test "updates inventory item and redirects on HTML success" do
    sign_in @user
    patch inventory_item_path(@inventory_item),
      params: { inventory_item: { quantity: 67 } }

    assert_redirected_to inventory_items_path
  end

  test "does not update with invalid quantity" do
    sign_in @user
    original_quantity = @inventory_item.quantity

    patch inventory_item_path(@inventory_item),
      params: { inventory_item: { quantity: -1 } },
      headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_equal original_quantity, @inventory_item.reload.quantity
  end

  test "redirects back with an alert on an invalid quantity over plain HTML" do
    sign_in @user
    original_quantity = @inventory_item.quantity

    patch inventory_item_path(@inventory_item), params: { inventory_item: { quantity: -1 } }

    assert_redirected_to inventory_items_path
    assert_match(/greater than or equal to 0/, flash[:alert])
    assert_equal original_quantity, @inventory_item.reload.quantity
  end

  test "saving never touches another account's quantity" do
    @inventory_item.update!(quantity: 5)
    sign_in @other_user
    patch inventory_item_path(@inventory_item), params: { inventory_item: { quantity: 99 } }

    assert_equal 5, @inventory_item.reload.quantity
    assert_equal 99, @other_user.inventory_items.find_by!(material: @material).quantity
  end

  test "two first saves at the same instant both succeed" do
    sign_out @user
    cookies[:guest_token] = "guest-inventory"
    guest = Guest.new(token: "guest-inventory")
    material = @material
    original = Guest.instance_method(:inventory_item_or_new)
    raced = false
    Guest.define_method(:inventory_item_or_new) do |wanted|
      item = original.bind_call(self, wanted)
      guest.save_inventory(material.id => 3) unless raced # the other request wins here
      raced = true
      item
    end

    patch inventory_item_path(@inventory_item), params: { inventory_item: { quantity: 8 } }
    assert_redirected_to inventory_items_path
    assert_nil flash[:alert]
    assert_equal [ 8 ], guest.inventory_items.pluck(:quantity)
  ensure
    Guest.remove_method(:inventory_item_or_new)
  end

  test "a guest's save creates only their row and replaces the card" do
    sign_out @user
    cookies[:guest_token] = "guest-inventory"
    2.times do |i|
      patch inventory_item_path(@inventory_item), params: { inventory_item: { quantity: 12 + i } }, as: :turbo_stream
      assert_response :ok
    end

    assert_match "inventory_item_material_#{@material.id}", response.body
    assert_equal [ 13 ], Guest.new(token: "guest-inventory").inventory_items.pluck(:quantity)
    assert_equal 0, @inventory_item.reload.quantity
  end

  test "updates inventory item quantity with plan filter active" do
    weapon = Weapon.find_by!(name: "Kumokiri")
    plan = Plan.create!(
      user: @user,
      subject: weapon,
      plan_data: { "input" => {}, "output" => {} }
    )

    sign_in @user
    patch inventory_item_path(@inventory_item, plan_id: plan.id),
      params: { inventory_item: { quantity: 42 } },
      headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_equal 42, @inventory_item.reload.quantity
  end
end

class InventoryItemsControllerPlanFilterTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  setup do
    @user = User.create!(email: "inventory_plan_filter@example.com", password: "password123")
    @weapon = Weapon.find_by!(name: "Kumokiri")
    sign_in @user
  end

  test "a chosen plan keeps its materials and every EXP item it can use, in game order" do
    plan = PlanForm.new(levels).save(@user, nil)
    get inventory_items_path(plan_id: plan.id)

    shown = Material.where(id: plan.plan_data["output"].keys).or(Material.where(material_type: "weapon_exp"))
    in_order = shown.sort_by { |material| [ Material::MATERIAL_TYPE_ORDER.index(material.material_type), material.id ] }
    assert_equal in_order.map(&:name), css_select(".item-name").map { |name| name.text.strip }
    assert_select ".qty-display", text: %r{0 / }, minimum: plan.plan_data["output"].size
  end

  test "saving one tier updates the cards of its whole set against the chosen plan" do
    seed = Material.find_by!(name: "Cadence Seed")
    bud = Material.find_by!(name: "Cadence Bud")
    chosen = Plan.create!(user: @user, subject: @weapon, plan_data: { "input" => {}, "output" => { bud.id => 7 } })
    Plan.create!(user: @user, subject: Weapon.first, plan_data: { "input" => {}, "output" => { bud.id => 100 } })
    patch inventory_item_path(seed.snake_case_name, plan_id: chosen.id), params: { inventory_item: { quantity: 9 } }, headers: STREAM

    targets = css_select("turbo-stream[action=replace]").map { |stream| stream["target"] }.uniq
    assert_equal Material.where(item_group_id: seed.item_group_id).ids.map { |id| "inventory_item_material_#{id}" }.sort, targets.sort
    assert_select "turbo-stream[target=inventory_item_material_#{bud.id}] .qty-display", text: "0 / 7"
    assert_select "turbo-stream[target=inventory_item_material_#{bud.id}] .synthesis-badge .badge-count", text: "3"
  end

  test "a material without a set refreshes only its own card, and EXP items their type" do
    exp = Material.where(material_type: Plan::EXP_POTION_TYPE_MAP["Weapon"])
    { Material.where(name: "Shell Credit") => "shell_credit", exp => exp.first.snake_case_name }.each do |expected, key|
      patch inventory_item_path(key), params: { inventory_item: { quantity: 9 } }, headers: STREAM

      targets = css_select("turbo-stream[action=replace][target^=inventory_item_material_]").map { |stream| stream["target"] }
      assert_equal expected.ids.map { |id| "inventory_item_material_#{id}" }.sort, targets.sort
    end
  end

  test "a chosen plan without calculated materials needs nothing" do
    plan = Plan.create!(user: @user, subject: @weapon, plan_data: { "input" => {} })

    get inventory_items_path(plan_id: plan.id)
    assert_response :ok
    patch inventory_item_path("cadence_seed", plan_id: plan.id), params: { inventory_item: { quantity: 9 } }, headers: STREAM
    assert_response :ok
  end

  test "a quantity that cannot be saved comes back in the dialog" do
    patch inventory_item_path("cadence_seed"), params: { inventory_item: { quantity: -1 } }, headers: STREAM

    assert_select "turbo-stream[action=replace][target=modal] input[name='inventory_item[quantity]'][value='-1']"
  end

  private

  def levels(**changes)
    { subject_type: "Weapon", subject_id: @weapon.id, current_level: 1, target_level: 20, current_ascension_rank: 0, target_ascension_rank: 1 }.merge(changes)
  end
end
