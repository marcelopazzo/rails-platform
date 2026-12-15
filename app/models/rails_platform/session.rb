module RailsPlatform
  # A signed-in browser. It ends when the user signs out, session_max_age
  # after sign-in whatever happens, or after session_idle_timeout without a
  # request, so a stolen cookie doesn't work forever. `updated_at` is the
  # last use, written at most once per TOUCH_INTERVAL.
  class Session < ApplicationRecord
    TOUCH_INTERVAL = 1.hour

    belongs_to :user, class_name: RailsPlatform.config.user_class, inverse_of: :sessions

    scope :active, ->(now = Time.current) {
      where(created_at: (now - max_age).., updated_at: (now - idle_timeout)..)
    }
    scope :expired, ->(now = Time.current) { where.not(id: active(now)) }

    def self.max_age = RailsPlatform.config.session_max_age
    def self.idle_timeout = RailsPlatform.config.session_idle_timeout

    # The active session a request's signed cookie points to, recording the
    # use. Takes a cookie jar (`cookies` in a controller or an Action Cable
    # connection, `request.cookie_jar` in a route constraint), so code
    # outside the controllers signs people in the same way.
    def self.from_cookies(cookies)
      id = cookies.signed[RailsPlatform.config.session_cookie]
      return unless id

      active.find_by(id:)&.tap(&:used!)
    end

    def expired?(now = Time.current)
      created_at < now - self.class.max_age || updated_at < now - self.class.idle_timeout
    end

    # Records this use, so the idle timeout counts from the last request.
    def used!(now = Time.current)
      touch(time: now) if updated_at < now - TOUCH_INTERVAL
    end
  end
end
