defmodule FocusGuildWeb.ConnCase do
  @moduledoc false
  use ExUnit.CaseTemplate

  using do
    quote do
      @endpoint FocusGuildWeb.Endpoint

      use FocusGuildWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import FocusGuildWeb.ConnCase
    end
  end

  setup tags do
    FocusGuild.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
