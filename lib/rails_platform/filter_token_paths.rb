module RailsPlatform
  # Password reset, invitation and email confirmation tokens travel in the
  # path (/passwords/<token>/edit, /invitations/<token>,
  # /email_confirmations/<token>), where `filter_parameters` doesn't reach:
  # the "Started GET ..." log line prints `filtered_path`, which only filters
  # the query string. Masked there too, wherever the host mounts the routes
  # (a locale scope, a prefix). Redirects back to those pages (a failed
  # reset, a throttled invitation) log `filtered_location`, which
  # `filter_redirect` controls; the engine adds TOKEN_PATH to it.
  module FilterTokenPaths
    TOKEN_PATH = %r{(/(?:passwords|invitations|email_confirmations)/)(?!new(?:[/?#]|\z))[^/?#\s]+}

    def filtered_path = super.gsub(TOKEN_PATH, '\1[FILTERED]')
  end
end
