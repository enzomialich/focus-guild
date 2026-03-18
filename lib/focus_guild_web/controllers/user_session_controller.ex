defmodule FocusGuildWeb.UserSessionController do
  use FocusGuildWeb, :controller
  require Logger

  alias FocusGuild.Accounts
  alias FocusGuildWeb.UserAuth

  def create(conn, %{"user" => %{"email" => email, "password" => password}}) do
    if user = Accounts.get_user_by_email_and_password(email, password) do
      Logger.info("User logged in via session",
        module: __MODULE__,
        user_id: user.id,
        username: user.username,
        email: user.email
      )

      UserAuth.log_in_user(conn, user)
    else
      Logger.warning("Login attempt failed",
        module: __MODULE__,
        email: email
      )

      conn
      |> put_flash(:error, "Invalid email or password")
      |> put_flash(:email, String.slice(email, 0, 160))
      |> redirect(to: ~p"/login")
    end
  end

  def delete(conn, _params) do
    user = conn.assigns[:current_user]

    Logger.info("User logged out",
      module: __MODULE__,
      user_id: user && user.id,
      username: user && user.username,
      email: user && user.email
    )

    UserAuth.log_out_user(conn)
  end
end
