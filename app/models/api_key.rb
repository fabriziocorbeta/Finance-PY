class ApiKey < ApplicationRecord
  include Encryptable

  belongs_to :user

  # Encrypt display_key if ActiveRecord encryption is configured
  if encryption_ready?
    encrypts :display_key, deterministic: true
  end

  # Constants
  SOURCES = [ "web", "mobile", "monitoring", "ios_shortcut" ].freeze
  DEMO_MONITORING_KEY = "demo_monitoring_key_a1b2c3d4e5f6g7h8i9j0k1l2m3n4o5p6"

  # "web" keys are the ones a user generates themselves in Settings and can
  # end up embedded in a URL outside the app's control (e.g. pasted into a
  # Google Sheets =IMPORTDATA formula for the reports export feature) -- so
  # they default to a short lifetime rather than living forever. "mobile" and
  # "monitoring" keys are provisioned by the app itself and stay unaffected.
  # "ios_shortcut" keys are scoped strictly to Apple Pay / iOS Shortcuts and
  # default to a 1-year lifetime.
  WEB_KEY_LIFETIME = 90.days
  IOS_SHORTCUT_KEY_LIFETIME = 1.year

  # Validations
  validates :display_key, presence: true, uniqueness: true
  validates :name, presence: true
  validates :scopes, presence: true
  validates :source, presence: true, inclusion: { in: SOURCES }
  validate :scopes_not_empty
  validate :ios_shortcut_scope_matches_source
  validate :one_active_key_per_user_per_source, on: :create

  # Callbacks
  before_validation :set_display_key
  before_validation :set_default_expiration, on: :create
  before_destroy :prevent_demo_monitoring_key_destroy!

  # Scopes
  scope :active, -> { where(revoked_at: nil).where("expires_at IS NULL OR expires_at > ?", Time.current) }
  scope :visible, -> { where.not(display_key: DEMO_MONITORING_KEY) }
  scope :web, -> { where(source: "web") }
  scope :ios_shortcut, -> { where(source: "ios_shortcut") }

  # Class methods
  def self.find_by_value(plain_key)
    return nil unless plain_key

    # Find by encrypted display_key (deterministic encryption allows querying)
    # Bypass RLS because this happens during API authentication before a family context is set.
    # :user is eager-loaded inside the same block: callers (reports_controller,
    # mcp_controller, Api::V1::BaseController) all read api_key.user right
    # after this returns, by which point the bypass has already reset --
    # without this, that association lazy-loads under no family context at
    # all and silently returns nil instead of the real user.
    record = RlsContext.with_auth_bypass { find_by(display_key: plain_key)&.tap { |k| k.user } }
    return record if record&.active?
    nil
  end

  def self.generate_secure_key
    SecureRandom.hex(32)
  end

  # Instance methods
  def active?
    !revoked? && !expired?
  end

  def revoked?
    revoked_at.present?
  end

  def expired?
    expires_at.present? && expires_at < Time.current
  end

  def key_matches?(plain_key)
    display_key == plain_key
  end

  def revoke!
    raise ActiveRecord::RecordNotDestroyed, "Cannot revoke demo monitoring API key" if demo_monitoring_key?
    update!(revoked_at: Time.current)
  end

  def delete
    raise ActiveRecord::RecordNotDestroyed, "Cannot destroy demo monitoring API key" if demo_monitoring_key?
    super
  end

  def demo_monitoring_key?
    display_key == DEMO_MONITORING_KEY
  end

  def ios_shortcut?
    source == "ios_shortcut" || Array(scopes).include?("ios_shortcut")
  end

  def update_last_used!
    update_column(:last_used_at, Time.current)
  end

  # Get the plain text API key for display (automatically decrypted by Rails)
  def plain_key
    display_key
  end

  # Temporarily store the plain key for creation flow
  attr_accessor :key

  private

    def set_display_key
      if key.present?
        self.display_key = key
      end
    end

    def set_default_expiration
      case source
      when "web"
        self.expires_at ||= WEB_KEY_LIFETIME.from_now
      when "ios_shortcut"
        self.expires_at ||= IOS_SHORTCUT_KEY_LIFETIME.from_now
      end
    end

    def scopes_not_empty
      if scopes.blank? || (scopes.is_a?(Array) && (scopes.empty? || scopes.all?(&:blank?)))
        errors.add(:scopes, "must include at least one permission")
      elsif scopes.is_a?(Array) && scopes.length > 1
        errors.add(:scopes, "can only have one permission level")
      elsif scopes.is_a?(Array) && !%w[read read_write ios_shortcut].include?(scopes.first)
        errors.add(:scopes, "must be 'read', 'read_write', or 'ios_shortcut'")
      end
    end

    def ios_shortcut_scope_matches_source
      return unless scopes.is_a?(Array) && scopes.first.present?

      if source == "ios_shortcut" && scopes.first != "ios_shortcut"
        errors.add(:scopes, "must be 'ios_shortcut' when source is 'ios_shortcut'")
      elsif source != "ios_shortcut" && scopes.first == "ios_shortcut"
        errors.add(:scopes, "can only use 'ios_shortcut' scope with source 'ios_shortcut'")
      end
    end

    def one_active_key_per_user_per_source
      if user&.api_keys&.active&.where(source: source)&.where&.not(id: id)&.exists?
        errors.add(:user, "can only have one active API key per source (#{source})")
      end
    end

    def prevent_demo_monitoring_key_destroy!
      return unless demo_monitoring_key?

      errors.add(:base, "Cannot destroy demo monitoring API key")
      throw(:abort)
    end
end
