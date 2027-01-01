require "application_system_test_case"

class PageScrollTest < ApplicationSystemTestCase
  test "the page behind the open phone menu does not scroll" do
    page.current_window.resize_to(375, 700)
    visit inventory_items_path

    find(".hamburger-btn").click
    assert_selector ".navbar-content.is-active"
    assert_page_stays

    find(".hamburger-btn").click
    assert_no_selector ".navbar-content.is-active"
    scroll_wheel
    assert_operator scroll_position, :>, 0
  end

  test "turning the phone with the menu open does not leave the page stuck" do
    page.current_window.resize_to(375, 800)
    visit inventory_items_path
    find(".hamburger-btn").click
    assert_selector ".navbar-content.is-active"

    page.current_window.resize_to(900, 700)
    scroll_wheel
    assert_operator scroll_position, :>, 0
  end

  test "the page behind an open dialog does not scroll" do
    visit inventory_items_path
    first("a[data-turbo-frame=modal]").click
    assert_selector ".modal-backdrop"
    assert_page_stays
  end

  private

  def assert_page_stays
    scroll_wheel
    assert_equal 0, scroll_position
  end

  def scroll_position = page.evaluate_script("window.scrollY")

  # A real wheel event: scripts can scroll a page that a person cannot.
  def scroll_wheel
    page.driver.browser.page.command("Input.dispatchMouseEvent", type: "mouseWheel", x: 180, y: 600, deltaX: 0, deltaY: 400)
    sleep 0.3
  end
end
