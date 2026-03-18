defmodule FocusGuild.LogJsonFormatter do
  @moduledoc """
  Elixir Logger formatter that outputs structured JSON lines.
  Includes OpenTelemetry trace_id/span_id from Logger metadata
  when available (via opentelemetry_logger_metadata).
  """

  @spec format(Logger.level(), Logger.message(), Logger.Formatter.time(), keyword()) :: iodata()
  def format(level, message, {date, time}, metadata) do
    ts = format_timestamp(date, time)

    entry =
      %{
        timestamp: ts,
        level: Atom.to_string(level),
        message: IO.iodata_to_binary(message)
      }
      |> put_if(:trace_id, metadata[:trace_id])
      |> put_if(:span_id, metadata[:span_id])
      |> put_if(:request_id, metadata[:request_id])
      |> put_if(:module, format_module(metadata[:module]))
      |> put_if(:function, metadata[:function])
      |> put_if(:line, metadata[:line])
      |> merge_extra(metadata)

    [Jason.encode_to_iodata!(entry), ?\n]
  rescue
    _ -> "#{inspect({level, message, metadata})}\n"
  end

  defp format_timestamp({year, month, day}, {hour, min, sec, _usec}) do
    :io_lib.format("~4..0B-~2..0B-~2..0BT~2..0B:~2..0B:~2..0B", [year, month, day, hour, min, sec])
    |> IO.iodata_to_binary()
  end

  defp format_module(nil), do: nil
  defp format_module(mod) when is_atom(mod), do: inspect(mod)
  defp format_module(mod), do: to_string(mod)

  defp put_if(map, _key, nil), do: map
  defp put_if(map, key, value), do: Map.put(map, key, value)

  @known_keys ~w(trace_id span_id request_id module function line
                  domain gl erl_level time pid mfa file initial_call
                  registered_name crash_reason ansi_color report_cb)a

  defp merge_extra(map, metadata) do
    metadata
    |> Keyword.drop(@known_keys)
    |> Enum.reduce(map, fn {k, v}, acc -> Map.put(acc, k, safe_value(v)) end)
  end

  defp safe_value(v) when is_binary(v), do: v
  defp safe_value(v) when is_number(v), do: v
  defp safe_value(v) when is_boolean(v), do: v
  defp safe_value(v) when is_atom(v), do: Atom.to_string(v)
  defp safe_value(v), do: inspect(v)
end
