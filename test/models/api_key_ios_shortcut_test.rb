# frozen_string_literal: true

require "test_helper"

class ApiKeyIosShortcutTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @user.api_keys.destroy_all
  end

  test "ios_shortcut key defaults to 1-year expiration and ios_shortcut? is true" do
    key = ApiKey.create!(
      user: @user,
      name: "iPhone Apple Pay",
      key: ApiKey.generate_secure_key,
      scopes: [ "ios_shortcut" ],
      source: "ios_shortcut"
    )

    assert key.ios_shortcut?
    assert key.active?
    assert_not_nil key.expires_at
    assert_in_delta 1.year.from_now.to_i, key.expires_at.to_i, 10
    assert_includes ApiKey.ios_shortcut, key
  end

  test "enforces exclusive matching between ios_shortcut source and scope" do
    mismatch_source = ApiKey.new(
      user: @user,
      name: "Bad Web Key",
      key: ApiKey.generate_secure_key,
      scopes: [ "ios_shortcut" ],
      source: "web"
    )
    assert_not mismatch_source.valid?
    assert_includes mismatch_source.errors[:scopes].join, "ios_shortcut"

    mismatch_scope = ApiKey.new(
      user: @user,
      name: "Bad Shortcut Key",
      key: ApiKey.generate_secure_key,
      scopes: [ "read_write" ],
      source: "ios_shortcut"
    )
    assert_not mismatch_scope.valid?
    assert_includes mismatch_scope.errors[:scopes].join, "ios_shortcut"
  end

  test "allows one active ios_shortcut key alongside one active web key" do
    web_key = ApiKey.create!(
      user: @user,
      name: "Web Key",
      key: ApiKey.generate_secure_key,
      scopes: [ "read" ],
      source: "web"
    )
    ios_key = ApiKey.create!(
      user: @user,
      name: "iOS Shortcut Key",
      key: ApiKey.generate_secure_key,
      scopes: [ "ios_shortcut" ],
      source: "ios_shortcut"
    )

    assert web_key.persisted?
    assert ios_key.persisted?

    second_ios = ApiKey.new(
      user: @user,
      name: "Second iOS Key",
      key: ApiKey.generate_secure_key,
      scopes: [ "ios_shortcut" ],
      source: "ios_shortcut"
    )
    assert_not second_ios.valid?
    assert second_ios.errors[:user].any?
  end
end
