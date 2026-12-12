# frozen_string_literal: true

# Gulfotel (ported from the Swiss Blue dashboard, Dec 2026): a newly added team member starts "Online" with
# "mark offline automatically" off, instead of Chatwoot's default "Offline". Auto-assignment only gives chats to
# Online agents, so new staff receive chats from day one. After that each person switches Online / Busy / Offline
# themselves as in stock Chatwoot; nothing is enforced.
# Copied into config/initializers by rebrand.rb. Written against Chatwoot v4.19.0: re-check AccountUser on upgrades.
module GulfotelOnlineDefault
  def self.apply!
    return if AccountUser.instance_variable_get(:@gulfotel_online_default)

    AccountUser.class_eval do
      before_validation :gulfotel_default_online, on: :create

      private

      def gulfotel_default_online
        self.availability = :online
        self.auto_offline = false
      end
    end

    AccountUser.instance_variable_set(:@gulfotel_online_default, true)
  end
end

Rails.application.config.to_prepare { GulfotelOnlineDefault.apply! }
