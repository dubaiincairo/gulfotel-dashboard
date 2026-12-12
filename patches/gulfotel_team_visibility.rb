# frozen_string_literal: true

# Gulfotel: team-only visibility for agents (ported from the Swiss Blue dashboard, Dec 2026).
# An agent who belongs to at least one team of the account sees only:
#   - conversations of their own team(s),
#   - conversations with no team yet (so new chats are never lost before someone routes them),
#   - conversations assigned to them or where they are a participant.
# Administrators, the agent bot, and agents who are in no team keep Chatwoot's normal (inbox-based) view,
# so a hotel that does not use teams sees no change.
#
# Covers every place an agent can see a conversation: lists, counts and bulk actions
# (Conversations::PermissionFilterService), opening a conversation (ConversationPolicy#show?), search
# (SearchService), live websocket updates (ActionCableListener#user_tokens) and "new conversation"
# notifications (NotificationListener).
# Copied into config/initializers by rebrand.rb. Written against Chatwoot v4.19.0: re-check every hook on upgrades.
module GulfotelTeamVisibility
  module_function

  def team_ids_for(user, account)
    TeamMember.joins(:team).where(user_id: user.id, teams: { account_id: account.id }).pluck(:team_id)
  end

  # True when this user is an agent (not an administrator) who belongs to at least one team of the account.
  def restricted?(user, account)
    return false unless user.is_a?(User) && account
    return false unless account.account_users.find_by(user_id: user.id)&.agent?

    team_ids_for(user, account).any?
  end

  def visible_scope(conversations, user, account)
    team_ids = team_ids_for(user, account)
    participating = ConversationParticipant.where(account_id: account.id, user_id: user.id).select(:conversation_id)

    conversations.where(team_id: team_ids)
                 .or(conversations.where(team_id: nil))
                 .or(conversations.where(assignee_id: user.id))
                 .or(conversations.where(id: participating))
  end

  def can_see?(conversation, user)
    return true if conversation.team_id.nil?
    return true if conversation.assignee_id == user.id
    return true if TeamMember.exists?(team_id: conversation.team_id, user_id: user.id)

    conversation.id.present? && ConversationParticipant.exists?(conversation_id: conversation.id, user_id: user.id)
  end

  def conversation_from(event)
    data = event.respond_to?(:data) ? event.data : nil
    return unless data.is_a?(Hash)

    conversation = data[:conversation] || data[:message].try(:conversation)
    conversation.is_a?(Conversation) ? conversation : nil
  end

  module PermissionFilter
    def perform
      result = super
      return result unless GulfotelTeamVisibility.restricted?(user, account)

      GulfotelTeamVisibility.visible_scope(result, user, account)
    end
  end

  module Policy
    def show?
      return false unless super
      return true unless GulfotelTeamVisibility.restricted?(user, account)

      GulfotelTeamVisibility.can_see?(record, user)
    end
  end

  module Search
    private

    def filter_conversations
      result = super
      return result unless GulfotelTeamVisibility.restricted?(current_user, current_account)

      @conversations = GulfotelTeamVisibility.visible_scope(result, current_user, current_account)
    end

    def message_base_query
      query = super
      return query unless GulfotelTeamVisibility.restricted?(current_user, current_account)

      visible = GulfotelTeamVisibility.visible_scope(current_account.conversations, current_user, current_account)
      query.where(conversation_id: visible.select(:id))
    end
  end

  # Every public listener method receives one event. Remember its conversation for the duration of the call,
  # so user_tokens (which every conversation/message broadcast goes through) can drop agents outside the team.
  def cable_module
    Module.new do
      ActionCableListener.public_instance_methods(false).each do |name|
        define_method(name) do |event|
          previous = Thread.current[:gulfotel_cable_conversation]
          Thread.current[:gulfotel_cable_conversation] = GulfotelTeamVisibility.conversation_from(event)
          super(event)
        ensure
          Thread.current[:gulfotel_cable_conversation] = previous
        end
      end

      private

      def user_tokens(account, agents)
        conversation = Thread.current[:gulfotel_cable_conversation]
        if conversation&.team_id
          agents = agents.select do |agent|
            !GulfotelTeamVisibility.restricted?(agent, account) || GulfotelTeamVisibility.can_see?(conversation, agent)
          end
        end
        super(account, agents)
      end
    end
  end

  module Notifications
    def conversation_created(event)
      gulfotel_notify_creation(event)
    end

    def conversation_bot_handoff(event)
      gulfotel_notify_creation(event)
    end

    private

    def gulfotel_notify_creation(event)
      conversation, account = extract_conversation_and_account(event)
      return if conversation.pending?

      conversation.inbox.members.each do |agent|
        next if GulfotelTeamVisibility.restricted?(agent, account) && !GulfotelTeamVisibility.can_see?(conversation, agent)

        NotificationBuilder.new(
          notification_type: 'conversation_creation',
          user: agent,
          account: account,
          primary_actor: conversation
        ).perform
      end
    end
  end
end

Rails.application.config.to_prepare do
  {
    Conversations::PermissionFilterService => GulfotelTeamVisibility::PermissionFilter,
    ConversationPolicy => GulfotelTeamVisibility::Policy,
    SearchService => GulfotelTeamVisibility::Search,
    NotificationListener => GulfotelTeamVisibility::Notifications
  }.each { |klass, patch| klass.prepend(patch) unless klass < patch }

  unless ActionCableListener.instance_variable_get(:@gulfotel_patched)
    ActionCableListener.prepend(GulfotelTeamVisibility.cable_module)
    ActionCableListener.instance_variable_set(:@gulfotel_patched, true)
  end
end
