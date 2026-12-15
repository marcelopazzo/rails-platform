require "test_helper"

class RoutesTest < ActiveSupport::TestCase
  test "draws every group by default" do
    paths = draw { rails_platform_routes }

    assert_includes paths, "/session/new"
    assert_includes paths, "/session/others"
    assert_includes paths, "/passkeys/options"
    assert_includes paths, "/invitations/:token/accept"
  end

  test "only: and except: draw some groups, so the rest can go under another constraint" do
    sign_in = draw { rails_platform_routes only: :sessions }
    rest = draw { rails_platform_routes except: :sessions }

    assert_equal [ "/session", "/session/new", "/session/passkey", "/session/passkey/options" ], sign_in.uniq.sort
    assert_not_includes rest, "/session/new"
    assert_includes rest, "/session/others"
    assert_includes rest, "/registration/new"
  end

  test "an unknown group is an error, not a silently missing page" do
    assert_raises(ArgumentError) { draw { rails_platform_routes only: :session } }
    assert_raises(ArgumentError) { draw { rails_platform_routes except: :passkey } }
  end

  test "the host can draw the analytics relay itself" do
    with_config(analytics_relay_path: "/r") do
      assert_equal [ "/r/*path" ], draw { rails_platform_analytics_relay }.uniq
    end
  end

  private
    def draw(&block)
      routes = ActionDispatch::Routing::RouteSet.new
      routes.draw(&block)
      routes.routes.map { |route| route.path.spec.to_s.delete_suffix("(.:format)") }
    end
end
