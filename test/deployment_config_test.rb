require "test_helper"

# Settings that live outside the Rails app, checked as plain text.
class DeploymentConfigTest < ActiveSupport::TestCase
  def read(path) = Rails.root.join(path).read

  test "the image limits request bodies, leaving room for an inventory import" do
    limit = read("Dockerfile")[/\bMAX_REQUEST_BODY="(\d+)"/, 1].to_i

    assert_operator limit, :>=, 2 * InventoryImportsController::MAX_BYTES
  end

  test "the image leaves request logging to Rails, which filters secrets" do
    assert_match(/\bLOG_REQUESTS="false"/, read("Dockerfile"))
  end

  test "the image installs no development or test gems" do
    assert_match(/\bBUNDLE_WITHOUT="development:test"/, read("Dockerfile"))
  end

  test "CI runs without the app's master key" do
    assert_no_match(/RAILS_MASTER_KEY/, read(".github/workflows/ci.yml"))
  end

  test "CI's token can only read the repository" do
    assert_match(/^permissions:\n  contents: read\n/, read(".github/workflows/ci.yml"))
  end

  test "third-party CI actions are pinned to a commit" do
    uses = read(".github/workflows/ci.yml").scan(/^\s*(?:- )?uses: (\S+)/).flatten.reject { |action| action.start_with?("actions/") }

    assert_not_empty uses
    uses.each { |action| assert_match(/@\h{40}\z/, action) }
  end

  test "sign-in accepts the same hosts as the app" do
    assert_match(/^  OmniAuth\.config\.allowed_hosts = config\.hosts$/, read("config/environments/production.rb"))
  end

  test "the local database listens on this computer only" do
    ports = read("docker-compose.yml").scan(/^\s*- "?([\d.:]+:5432)"?/).flatten

    assert_equal [ "127.0.0.1:5432:5432" ], ports
  end
end
