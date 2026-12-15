namespace :rails_platform do
  desc "Email an invitation: EMAIL=someone@example.com [LOCALE=pt-BR]"
  task invite: :environment do
    email = ENV.fetch("EMAIL") { abort "EMAIL=someone@example.com is required" }
    invitation = RailsPlatform::Invitation.email!(email:, locale: ENV["LOCALE"])
    puts "Invitation ##{invitation.id} sent to #{invitation.email}, valid until #{invitation.expires_at}."
  end

  desc "Create a shared invitation link: [USES=1] [DAYS=7]"
  task invite_link: :environment do
    invitation = RailsPlatform::Invitation.link!(max_uses: Integer(ENV.fetch("USES", "1")), valid_days: ENV["DAYS"]&.then { Integer(it) })
    puts "Token: #{invitation.token} (#{invitation.max_uses} uses, valid until #{invitation.expires_at})."
    puts "Link path: /invitations/#{invitation.token}"
  end

  desc "Delete expired sessions"
  task prune_sessions: :environment do
    puts "Deleted #{RailsPlatform::Session.expired.delete_all} expired sessions."
  end
end
