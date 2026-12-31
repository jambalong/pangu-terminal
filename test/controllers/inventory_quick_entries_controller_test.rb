require "test_helper"

class InventoryQuickEntriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email: "quick@example.com", password: "password123")
    @shell = Material.find_by!(name: "Shell Credit")
    @core = Material.find_by!(name: "Basic Energy Core")
    sign_in @user
  end

  def quantity_of(material) = @user.inventory_items.find_by(material: material)&.quantity

  test "a guest saves into their own inventory" do
    sign_out @user
    cookies[:guest_token] = "guest-quick"
    get inventory_quick_entry_path
    assert_response :ok

    patch inventory_quick_entry_path, params: { quantities: { @shell.id => "5" } }
    assert_equal [ 5 ], Guest.new(token: "guest-quick").inventory_items.where(material: @shell).pluck(:quantity)
    assert_not_equal 5, quantity_of(@shell)
  end

  test "lists every material with labelled inputs when there are no plans" do
    get inventory_quick_entry_path

    assert_response :ok
    assert_select "h1", text: "Quick entry"
    assert_select "input.quick-input", count: Material.count
    assert_select "label[for='quantity_#{@shell.id}']", text: /Shell Credit/
    assert_select "section[aria-labelledby] h2", minimum: 1
  end

  test "with plans it lists only the needed materials and says how to see them all" do
    Plan.create!(user: @user, subject: Weapon.find_by!(name: "Kumokiri"),
                 plan_data: { "input" => {}, "output" => { @shell.id.to_s => 25480 } })

    get inventory_quick_entry_path

    assert_select "input.quick-input", count: 1
    assert_select ".quick-needed", text: "plans need 25,480"
    assert_select "a", text: "Show every material"

    get inventory_quick_entry_path(all: 1)
    assert_select "input.quick-input", count: Material.count
    assert_select "a", text: "Show only what my plans need"
  end

  test "shows what is already owned and leaves zero blank" do
    @user.inventory_item_for(@shell).update!(quantity: 321)

    get inventory_quick_entry_path

    assert_select "input#quantity_#{@shell.id}[value='321']"
    assert_select "input#quantity_#{@core.id}[value]", count: 0
  end

  test "saving updates the inventory and redirects with a message" do
    patch inventory_quick_entry_path, params: { quantities: { @shell.id => "1,500", @core.id => "2k" } }

    assert_redirected_to inventory_quick_entry_path
    assert_equal "Saved 2 materials.", flash[:notice]
    assert_equal [ 1500, 2000 ], [ quantity_of(@shell), quantity_of(@core) ]
  end

  test "saving with nothing changed says so, and keeps the all-materials view" do
    patch inventory_quick_entry_path, params: { all: 1, quantities: { @shell.id => "" } }

    assert_redirected_to inventory_quick_entry_path(all: 1)
    assert_equal "Nothing changed.", flash[:notice]
  end

  test "a bad entry saves nothing, names the field and keeps what was typed" do
    patch inventory_quick_entry_path, params: { quantities: { @shell.id => "100", @core.id => "plenty" } }

    assert_response :unprocessable_content
    assert_select ".quick-errors[role=alert]", text: /Nothing was saved/
    assert_select ".quick-errors a[href='#quantity_#{@core.id}']", text: "Basic Energy Core"
    assert_select "input#quantity_#{@core.id}[aria-invalid=true][value='plenty'][aria-describedby='error_#{@core.id}']"
    assert_select "input#quantity_#{@shell.id}[value='100']"
    assert_nil quantity_of(@shell)
  end

  test "unknown keys and other junk are ignored, not an error" do
    patch inventory_quick_entry_path, params: { quantities: { "0" => "5", "abc" => "5", @shell.id => "9" }, junk: "x" }

    assert_redirected_to inventory_quick_entry_path
    assert_equal 9, quantity_of(@shell)
  end

  test "a malformed quantities param does not crash" do
    patch inventory_quick_entry_path, params: { quantities: "nope" }

    assert_response :redirect
  end

  test "only the signed-in user's inventory changes" do
    other = User.create!(email: "quick_other@example.com", password: "password123")
    other.inventory_item_for(@shell).update!(quantity: 4)

    patch inventory_quick_entry_path, params: { quantities: { @shell.id => "1" } }

    assert_equal 4, other.inventory_items.find_by(material: @shell).quantity
  end

  # What a browser would post: every quantity and hidden shown value on the page.
  def form_values
    %w[quantities shown].to_h do |name|
      fields = css_select("input[name^='#{name}[']").to_h { |input| [ input["name"][/\d+/], input["value"].to_s ] }
      [ name.to_sym, fields ]
    end
  end

  test "saving one material does not undo a change made since the page was opened" do
    @user.save_inventory(@shell.id => 100)
    get inventory_quick_entry_path
    values = form_values
    @user.save_inventory(@shell.id => 40)
    values[:quantities][@core.id.to_s] = "3"

    patch inventory_quick_entry_path, params: values

    assert_equal "Saved 1 material.", flash[:notice]
    assert_equal [ 40, 3 ], [ quantity_of(@shell), quantity_of(@core) ]
  end

  test "a conflict asks first and saving again goes through" do
    @user.save_inventory(@shell.id => 100)
    get inventory_quick_entry_path
    values = form_values
    @user.save_inventory(@shell.id => 40)
    values[:quantities][@shell.id.to_s] = "110"

    patch inventory_quick_entry_path, params: values

    assert_response :unprocessable_content
    assert_select ".quick-errors[role=alert]", text: /You have 40 now, not 100/
    assert_select "input#quantity_#{@shell.id}[value='110']"
    assert_select "input[type=hidden][name='shown[#{@shell.id}]'][value='40']"
    assert_equal 40, quantity_of(@shell)

    patch inventory_quick_entry_path, params: form_values

    assert_redirected_to inventory_quick_entry_path
    assert_equal 110, quantity_of(@shell)
  end

  test "after a bad entry an unedited field shows what is owned now" do
    @user.save_inventory(@shell.id => 100)
    get inventory_quick_entry_path
    values = form_values
    @user.save_inventory(@shell.id => 40)
    values[:quantities][@core.id.to_s] = "plenty"

    patch inventory_quick_entry_path, params: values

    assert_select "input#quantity_#{@shell.id}[value='40']"
    assert_select "input[name='shown[#{@shell.id}]'][value='40']"
    assert_select "input#quantity_#{@core.id}[value='plenty']"
  end

  test "a conflict on a material no plan needs any more still shows its field" do
    plan = Plan.create!(user: @user, subject: Weapon.find_by!(name: "Kumokiri"),
                        plan_data: { "input" => {}, "output" => { @shell.id.to_s => 500 } })
    other = Plan.create!(user: @user, subject: Weapon.find_by!(name: "Emerald of Genesis"),
                         plan_data: { "input" => {}, "output" => { @core.id.to_s => 5 } })
    get inventory_quick_entry_path
    values = form_values
    plan.destroy!
    @user.save_inventory(@shell.id => 40)
    values[:quantities][@shell.id.to_s] = "110"

    patch inventory_quick_entry_path, params: values

    assert_response :unprocessable_content
    assert_select "input#quantity_#{@shell.id}[value='110']"
    assert_select "input[name='shown[#{@shell.id}]'][value='40']"
    assert other.persisted?
  end

  test "a guest gets the same protection, and a malformed shown param does not crash" do
    sign_out @user
    cookies[:guest_token] = "guest-quick"
    guest = Guest.new(token: "guest-quick")
    guest.save_inventory(@shell.id => 100)
    get inventory_quick_entry_path
    values = form_values
    guest.save_inventory(@shell.id => 40)
    values[:quantities][@shell.id.to_s] = "110"

    patch inventory_quick_entry_path, params: values

    assert_response :unprocessable_content
    assert_equal [ 40 ], guest.inventory_items.where(material: @shell).pluck(:quantity)

    patch inventory_quick_entry_path, params: { quantities: { @shell.id => "8" }, shown: "nope" }

    assert_response :redirect
    assert_equal [ 8 ], guest.inventory_items.where(material: @shell).pluck(:quantity)
  end

  test "the inventory page and the onboarding card link to quick entry" do
    get inventory_items_path
    assert_select "nav[aria-label='Inventory data'] a[href$='/inventory/quick']", text: "Quick entry"

    @user.update!(sol3_phase: 3)
    Plan.create!(user: @user, subject: Weapon.find_by!(name: "Kumokiri"), plan_data: { "input" => {}, "output" => {} })
    get authenticated_root_path
    assert_select ".onboarding-card a[href$='/inventory/quick']", text: "Enter inventory"
  end
end
