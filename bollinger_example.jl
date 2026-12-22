using Plots
using Statistics
using Dates
using Measures
using YFinance

# Parámetros
ticker = "NVDA"   # símbolo en Yahoo Finance
dias = 100        # días de cotización que se muestran en el gráfico

sma_win = 20      # ventana de la media/desviación de Bollinger
win = 50          # ventana de los alphas empíricos

# Descarga de datos reales. Hacen falta sma_win + win - 1 sesiones extra de
# calentamiento para que los indicadores estén definidos desde el primer día
# mostrado; se piden días naturales de sobra por fines de semana y festivos.
necesarios = dias + sma_win + win - 1
inicio = today() - Day(ceil(Int, necesarios * 7 / 5 * 1.1) + 15)
datos = get_prices(ticker, inicio, today() + Day(1))

# OHLC ajustados (autoadjust): se usa adjclose como cierre para que sea coherente
dates = Date.(datos["timestamp"])
open_p = datos["open"]
high = datos["high"]
low = datos["low"]
close_p = datos["adjclose"]

# Quitar sesiones con datos faltantes
ok = .!(isnan.(open_p) .| isnan.(high) .| isnan.(low) .| isnan.(close_p))
dates, open_p, high, low, close_p = dates[ok], open_p[ok], high[ok], low[ok], close_p[ok]
N = length(dates)
N >= necesarios || @warn "Solo hay $N sesiones para $ticker; se necesitan $necesarios"

# Ventana móvil: NaN si la ventana está incompleta o contiene NaN (como pandas)
function rolling(f, x::AbstractVector, w::Int)
    out = fill(NaN, length(x))
    for i in w:length(x)
        v = @view x[i-w+1:i]
        any(isnan, v) || (out[i] = f(v))
    end
    return out
end

# Indicadores
sma20 = rolling(mean, close_p, sma_win)
std20 = rolling(std, close_p, sma_win)     # std corregida (ddof=1)
z = (close_p .- sma20) ./ std20

# Alphas empíricos
alpha_up = rolling(v -> quantile(v, 0.975), z, win)
alpha_down = -rolling(v -> quantile(v, 0.025), z, win)

upper_std = sma20 .+ 2 .* std20
lower_std = sma20 .- 2 .* std20

upper_calib = sma20 .+ alpha_up .* std20
lower_calib = sma20 .- alpha_down .* std20

# Últimos `dias` días
idx = max(1, N - dias + 1):N
x = Dates.value.(dates[idx])   # eje numérico (días) para poder dibujar rectángulos
o, h, l, c = open_p[idx], high[idx], low[idx], close_p[idx]

# ───────────────────────── Estilo ─────────────────────────
const SURFACE = colorant"#fcfcfb"
const INK     = colorant"#1f1f1e"   # texto principal
const INK2    = colorant"#3d3c39"   # ejes, ticks y etiquetas de ejes
const GRID    = colorant"#e3e2de"
const UP      = colorant"#1a9e6f"   # vela alcista (hueca)
const DOWN    = colorant"#e34948"   # vela bajista (rellena)
const C_SMA   = colorant"#2a78d6"
const C_CAL   = colorant"#eb6834"
const C_STD   = colorant"#8d8c87"
const C_BAND  = colorant"#fbf1ec"   # C_CAL al 7% sobre SURFACE (opaco)
const C_AUP   = colorant"#2a78d6"
const C_ADN   = colorant"#eb6834"

gr()
default(
    fontfamily = "Helvetica",
    background_color = SURFACE,
    background_color_inside = SURFACE,
    foreground_color = INK,
    foreground_color_subplot = INK,
    foreground_color_border = INK,
    foreground_color_axis = INK,
    foreground_color_text = INK,
    foreground_color_guide = INK,
    foreground_color_title = INK,
    framestyle = :box,
    grid = true, gridcolor = GRID, gridalpha = 1, gridlinewidth = 0.6, gridstyle = :solid,
    tick_direction = :out,
    tickfontsize = 10, tickfontcolor = INK2,
    guidefontsize = 11, guidefontcolor = INK,
    titlefontsize = 13, titlelocation = :left, titlefontcolor = INK,
    legend = :outertop, legend_column = -1, legendfontsize = 10, legendfontcolor = INK,
    foreground_color_legend = nothing, background_color_legend = nothing,
)

# Ticks mensuales en castellano ("jun 2026")
const MESES = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
first_months = unique(firstdayofmonth.(dates[idx]))
tick_dates = filter(d -> d >= dates[idx[1]], first_months)
tick_x = Dates.value.(tick_dates)
tick_lbl = ["$(MESES[month(d)]) $(year(d))" for d in tick_dates]
xl = (x[1] - 2, x[end] + 7)   # hueco a la derecha para la etiqueta del precio
fmt(v) = string(round(v, digits=2))

# ─────────────────── 1. Velas y bandas ───────────────────
p1 = plot(; title="$ticker · Bandas de Bollinger estándar (2σ) vs. calibradas empíricamente (95%)",
    ylabel="Precio (\$)", xticks=(tick_x, fill("", length(tick_x))), xlims=xl)

# Zona entre bandas calibradas
plot!(p1, x, upper_calib[idx]; fillrange=lower_calib[idx], fillcolor=C_BAND,
    linecolor=C_BAND, linewidth=0, label="")

# Velas: mechas en una sola serie (segmentos separados por NaN)
bw = 0.32
for (sel, col) in ((c .>= o, UP), (c .< o, DOWN))
    wx = vcat([[xi, xi, NaN] for xi in x[sel]]...)
    wy = vcat([[li, hi, NaN] for (li, hi) in zip(l[sel], h[sel])]...)
    plot!(p1, wx, wy; color=col, linewidth=1, label="")
end
for i in eachindex(x)
    alcista = c[i] >= o[i]
    col = alcista ? UP : DOWN
    lo, hi = minmax(o[i], c[i])
    plot!(p1, Shape([x[i] - bw, x[i] + bw, x[i] + bw, x[i] - bw], [lo, lo, hi, hi]);
        fillcolor=alcista ? SURFACE : col, linecolor=col, linewidth=1, label="")
end

plot!(p1, x, upper_std[idx]; label="BB estándar (2σ)", color=C_STD, linestyle=:dash, linewidth=1.3)
plot!(p1, x, lower_std[idx]; label="", color=C_STD, linestyle=:dash, linewidth=1.3)
plot!(p1, x, upper_calib[idx]; label="BB calibradas (95%)", color=C_CAL, linewidth=2)
plot!(p1, x, lower_calib[idx]; label="", color=C_CAL, linewidth=2)
plot!(p1, x, sma20[idx]; label="SMA $sma_win", color=C_SMA, linewidth=2)

# Etiqueta con el último cierre
annotate!(p1, x[end] + 1, c[end],
    text(fmt(c[end]), 10, :left,
        c[end] >= o[end] ? UP : DOWN))

# ─────────────────── 2. Dinamismo de alphas ───────────────────
p2 = plot(; title="Dinamismo temporal de los multiplicadores α",
    ylabel="Multiplicador α", xticks=(tick_x, tick_lbl), xlims=xl)

hline!(p2, [2.0]; label="Gaussiano (α = 2)", color=C_STD, linestyle=:dash, linewidth=1.3)
plot!(p2, x, alpha_up[idx]; label="α sup · percentil 97,5", color=C_AUP, linewidth=2)
plot!(p2, x, alpha_down[idx]; label="α inf · percentil 2,5", color=C_ADN, linewidth=2)

# ─────────────────── Composición ───────────────────
fig = plot(p1, p2; layout=grid(2, 1, heights=[0.7, 0.3]),
    size=(1300, 850), dpi=150, link=:x,
    left_margin=6mm, right_margin=4mm, top_margin=2mm, bottom_margin=4mm)

savefig(fig, "grafico_definitivo_bb.png")
isinteractive() && display(fig)
