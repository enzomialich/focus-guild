defmodule FocusGuildWeb.Router do
  use FocusGuildWeb, :router

  import FocusGuildWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {FocusGuildWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_user
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", FocusGuildWeb do
    pipe_through [:browser, :redirect_if_user_is_authenticated]

    live_session :redirect_if_user_is_authenticated,
      on_mount: [{FocusGuildWeb.UserAuth, :redirect_if_user_is_authenticated}] do
      live "/login", UserLoginLive
      live "/register", UserRegistrationLive
    end

    post "/login", UserSessionController, :create
  end

  scope "/", FocusGuildWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{FocusGuildWeb.UserAuth, :ensure_authenticated}] do
      live "/", RoomLive.Index, :index
      live "/rooms/new", RoomLive.Index, :new
      live "/rooms/:slug", RoomLive.Show, :show
    end

    delete "/logout", UserSessionController, :delete
  end

  if Application.compile_env(:focus_guild, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser
      live_dashboard "/dashboard", metrics: FocusGuildWeb.Telemetry
    end
  end
end
