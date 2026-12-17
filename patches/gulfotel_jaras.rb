# frozen_string_literal: true

# Gulfotel Jaras (جَرَس): internal staff tickets inside the dashboard (ported from the Swiss Blue tickets, Dec 2026).
# A ticket is a conversation that the Jaras service creates with the custom attribute `ticket_number` and then gives to
# the branch team. Chatwoot v4.19.0 auto-assigns a team member whenever the team changes
# (AssignmentHandler#find_assignee_from_team); for tickets the branch decides who takes it, so nobody is picked
# automatically (the account's responsible person, if set, is assigned by the service). Guest chats keep Chatwoot's
# normal auto-assignment. Copied into config/initializers by rebrand.rb. Re-check on Chatwoot upgrades.
module GulfotelJarasNoAutoAssign
  private

  def find_assignee_from_team
    return nil if custom_attributes.to_h['ticket_number'].present?

    super
  end
end

Rails.application.config.to_prepare do
  Conversation.prepend(GulfotelJarasNoAutoAssign) unless Conversation.ancestors.include?(GulfotelJarasNoAutoAssign)
end
