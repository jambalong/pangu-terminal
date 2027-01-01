require "application_system_test_case"

class InventoryImportTest < ApplicationSystemTestCase
  test "the file picker looks like a button" do
    visit inventory_import_path

    background, border = evaluate_script(<<~JS)
      (() => {
        const style = getComputedStyle(document.querySelector("input[type=file]"), "::file-selector-button");
        return [ style.backgroundColor, style.borderTopWidth ];
      })()
    JS

    assert_not_equal "rgba(0, 0, 0, 0)", background
    assert_equal "1px", border
  end
end
