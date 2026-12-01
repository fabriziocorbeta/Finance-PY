class PushSubscription < ApplicationRecord
  belongs_to :family
  belongs_to :user

  validates :endpoint, presence: true, uniqueness: { scope: :user_id }
  validates :p256dh, presence: true
  validates :auth, presence: true

  def deliver!(title:, body:, url: "/", tag: nil)
    WebPushSender.new(self).send_notification(
      title: title,
      body: body,
      url: url,
      tag: tag
    )
    update_column(:last_notified_at, Time.current)
  end
end
