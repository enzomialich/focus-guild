defmodule FocusGuild.Accounts do
  @moduledoc """
  Context for user account management.
  """
  require Logger
  require OpenTelemetry.Tracer, as: Tracer

  alias FocusGuild.Repo
  alias FocusGuild.Accounts.User

  def get_user(id) when is_integer(id), do: Repo.get(User, id)
  def get_user(_), do: nil

  def get_user!(id), do: Repo.get!(User, id)

  def get_user_by_email(email) when is_binary(email) do
    Repo.get_by(User, email: email)
  end

  def get_user_by_email_and_password(email, password)
      when is_binary(email) and is_binary(password) do
    Tracer.with_span "accounts.authenticate", attributes: %{"user.email" => email} do
      Logger.info("Authentication attempt", module: __MODULE__, email: email)

      user = get_user_by_email(email)
      authenticated = User.valid_password?(user, password)

      Tracer.set_attributes(%{
        "auth.success" => authenticated,
        "user.id" => if(authenticated, do: user.id, else: 0)
      })

      if authenticated do
        Logger.info("Authentication succeeded",
          module: __MODULE__,
          user_id: user.id,
          username: user.username
        )

        user
      else
        Logger.warning("Authentication failed", module: __MODULE__, email: email)
        nil
      end
    end
  end

  def register_user(attrs) do
    Tracer.with_span "accounts.register" do
      Logger.info("User registration attempt",
        module: __MODULE__,
        email: attrs["email"] || attrs[:email]
      )

      result =
        %User{}
        |> User.registration_changeset(attrs)
        |> Repo.insert()

      case result do
        {:ok, user} ->
          Tracer.set_attributes(%{
            "user.id" => user.id,
            "user.username" => user.username,
            "user.email" => user.email,
            "register.success" => true
          })

          Logger.info("User registered successfully",
            module: __MODULE__,
            user_id: user.id,
            username: user.username,
            email: user.email
          )

        {:error, changeset} ->
          Tracer.set_attributes(%{"register.success" => false})

          Logger.warning("User registration failed",
            module: __MODULE__,
            errors: inspect(changeset.errors)
          )
      end

      result
    end
  end

  def change_user_registration(%User{} = user, attrs \\ %{}) do
    User.registration_changeset(user, attrs, hash_password: false)
  end
end
