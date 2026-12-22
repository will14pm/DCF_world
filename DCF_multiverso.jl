# Simulación "Multiverso" DCF — Barrido 7D sobre los 4 modelos + promedio
using Printf
using Statistics
using Plots
using LaTeXStrings

# ==============================================================================
# 1. VARIABLES DEL MULTIVERSO (7 dimensiones equilibradas en formato LinRange)
# ==============================================================================
# Malla equilibrada: 16 * 4 * 5 * 9 * 5 * 5 * 3 = 216.000 escenarios/modelo
# (más resolución en WACC y mc, que concentran la mayor elasticidad)
mc_range         = LinRange(-0.15, 0.10, 16)    # Ajuste progresivo hasta 2030 (-15% a +10%)
g_terminal_range = LinRange(0.020, 0.035, 4)    # Crecimiento a perpetuidad (2,0% a 3,5%)
multiplo_range   = LinRange(10.0,  18.0,  5)    # Múltiplo de salida EV/FCF en 2030 (10x a 18x)
wacc_range       = LinRange(0.085, 0.115, 9)    # Tasa de descuento WACC (8,5% a 11,5%)
pct_sbc_range    = LinRange(0.12,  0.24,  5)    # SBC como % del FCF consenso (12% a 24%)
pct_ros_range    = LinRange(0.10,  0.50,  5)    # Recompras brutas como % del FCF (10% a 50%)
pct_capex_range  = LinRange(0.006, 0.030, 3)    # CapEx total como % del Revenue (0,6% a 3,0%)

# ==============================================================================
# 2. DATOS BASE DE LA EMPRESA (2027E–2030E, 4 años futuros, en miles de millones / B)
# ==============================================================================
# Excluimos 2026E (ya casi cerrado a dic-2026 y reflejado en deuda_neta de Q3)
# para evitar doble conteo del flujo de caja de 2026 (~$3,40/acción).
fcfs            = [12.86, 14.49, 16.51, 18.515]   # FCF consenso 2027E–2030E (B)
revenues        = [67.65, 77.70, 86.40, 95.25]    # Ingresos estimados 2027E–2030E (B)
margen_ebit     = [0.1575, 0.179, 0.195, 0.200]   # Margen EBIT GAAP 2027E–2030E (ya incluye SBC)
tasa_impositiva = 0.23                            # Tasa efectiva Non-GAAP normalizada (τ)
pct_da          = 0.013                           # D&A contable puro (~1,3% Rev, sin SBC ni extraordinarios)
pct_capex_base  = 0.006                           # CapEx base ya incluido en el FCF consenso (0,6% Rev)
pct_delta_wc    = 0.00                            # ΔCapital Circulante (% Revenue, conservador)

deuda_neta      = 5.35                            # EV - Market Cap Koyfin (121.31 - 115.96 B; incluye leases; conserva Q4 2026 y participaciones como colchón)
acciones        = 2.09                            # Acciones diluidas en circulación (B, incluye RSUs/opciones; básicas = 2.042 B)
precio_actual   = 56.7                            # Cotización actual de mercado a 16 dic 2026 ($)

# ==============================================================================
# 3. MOTOR DE CÁLCULO DEL TENSOR 8D: (5, mc, g, multiplo, wacc, sbc, ros, capex)
# ==============================================================================
function aplicar_escenario(serie::AbstractVector{<:Real}, mc::Real)
    n = length(serie)
    return [serie[t] * (1 + mc * (t / n)) for t in 1:n]
end

"""
Calcula el FCF ex-SBC directamente desde NOPAT usando D&A contable puro:
como `margen_ebit` es GAAP (ya resta el SBC), no debe restarse `pct_sbc` de nuevo.
"""
function fcfs_ex_sbc_desde_revenue(
    revs::AbstractVector{<:Real},
    m_ebit::AbstractVector{<:Real},
    tau::Real,
    p_da::Real,
    p_capex::Real,
    p_dwc::Real
)
    return revs .* (m_ebit .* (1 - tau) .+ p_da .- p_capex .- p_dwc)
end

"""
Valora una serie anual de FCF ex-SBC (`fcf_adj`) con su valor terminal (`vt_adj`)
y aplica recompras NETAS (`ros_neto_sobre_adj * fcf_adj[t]`) a un precio evolutivo `P_t`
que converge progresivamente desde `p_actual` hacia el valor intrínseco del escenario.
"""
@inline function precio_con_ros_evolutivo(
    fcf_adj::Vector{Float64},
    disc::Vector{Float64},
    vp_adj::Float64,
    vt_adj::Float64,
    deuda::Float64,
    accs::Float64,
    ros_neto_sobre_adj::Float64,
    p_actual::Float64
)
    n = length(fcf_adj)
    equity_0 = vp_adj + vt_adj / disc[n] - deuda
    v0 = equity_0 / accs

    if ros_neto_sobre_adj <= 0.0
        return v0
    end

    # Precio de recompra anual P_t: converge de p_actual hacia v0 componiendo al WACC
    v_target = max(v0, 1.0)
    vp_ros = 0.0
    acciones_retiradas = 0.0
    inv_np1 = 1.0 / (n + 1)
    @inbounds for t in 1:n
        ros_t = fcf_adj[t] * ros_neto_sobre_adj
        if ros_t > 0.0
            d_t = disc[t]
            alpha = t * inv_np1
            p_t = (p_actual * (1.0 - alpha) + v_target * alpha) * d_t
            vp_ros += ros_t / d_t
            acciones_retiradas += ros_t / p_t
        end
    end

    acciones_finales = accs - acciones_retiradas
    return (equity_0 - vp_ros) / acciones_finales
end

function simular_multiverso(
    fcfs, revenues, margen_ebit, tasa_impositiva, pct_da, pct_capex_base, pct_delta_wc,
    deuda_neta, acciones, precio_actual,
    mc_range, g_range, mult_range, wacc_range, sbc_range, ros_range, capex_range
)
    @assert minimum(wacc_range) > maximum(g_range) "Todo WACC debe ser mayor que todo g_terminal."
    @assert all(0 .<= sbc_range .< 1) "pct_sbc debe estar en [0, 1)."
    @assert all(0 .<= ros_range .<= 1) "pct_ros debe estar en [0, 1]."

    n_mc    = length(mc_range)
    n_g     = length(g_range)
    n_mult  = length(mult_range)
    n_wacc  = length(wacc_range)
    n_sbc   = length(sbc_range)
    n_ros   = length(ros_range)
    n_capex = length(capex_range)
    n_anios = length(fcfs)

    # Precalcular series escaladas por mc
    fcfs_mc = [aplicar_escenario(fcfs, m) for m in mc_range]
    revs_mc = [aplicar_escenario(revenues, m) for m in mc_range]

    disc_pow = [Float64[(1 + w)^t for t in 1:n_anios] for w in wacc_range]

    # Precalcular FCF consenso (ajustado por CapEx incremental > pct_capex_base) y FCF ex-SBC desde Revenue
    fcf_dir_bruto = Array{Vector{Float64}, 2}(undef, n_mc, n_capex)
    vp_dir_bruto  = Array{Float64, 3}(undef, n_mc, n_wacc, n_capex)

    fcf_rev_adj   = Array{Vector{Float64}, 2}(undef, n_mc, n_capex)
    vp_rev_adj    = Array{Float64, 3}(undef, n_mc, n_wacc, n_capex)

    for ic in 1:n_capex
        capex = Float64(capex_range[ic])
        capex_inc = max(0.0, capex - Float64(pct_capex_base))
        for imc in 1:n_mc
            # 1) Consenso FCF: solo resta CapEx incremental (el 0,6% base ya está dentro del consenso)
            f_dir = Float64[fcfs_mc[imc][t] - revs_mc[imc][t] * capex_inc for t in 1:n_anios]
            fcf_dir_bruto[imc, ic] = f_dir

            # 2) Revenue / NOPAT: D&A puro (1,3%) + EBIT GAAP => ya es FCF ex-SBC (no se vuelve a restar SBC)
            f_rev = Float64.(fcfs_ex_sbc_desde_revenue(revs_mc[imc], margen_ebit, tasa_impositiva, pct_da, capex, pct_delta_wc))
            fcf_rev_adj[imc, ic] = f_rev

            for iw in 1:n_wacc
                d = disc_pow[iw]
                vp_dir_bruto[imc, iw, ic] = sum(f_dir[t] / d[t] for t in 1:n_anios)
                vp_rev_adj[imc, iw, ic]   = sum(f_rev[t] / d[t] for t in 1:n_anios)
            end
        end
    end

    # Tensor resultado: 5 componentes x 7 dimensiones
    tensor = Array{Float64, 8}(undef, 5, n_mc, n_g, n_mult, n_wacc, n_sbc, n_ros, n_capex)

    deuda = Float64(deuda_neta)
    accs  = Float64(acciones)
    p_act = Float64(precio_actual)
    fcf_dir_adj_buf = Vector{Float64}(undef, n_anios)

    @inbounds for ic in 1:n_capex
        for ir in 1:n_ros
            p_ros = Float64(ros_range[ir])
            for is in 1:n_sbc
                p_sbc = Float64(sbc_range[is])
                factor_sbc = 1.0 - p_sbc
                # Solo las recompras NETAS por encima del SBC reducen el número de acciones
                p_ros_neto = max(0.0, p_ros - p_sbc)
                ros_neto_sobre_adj = min(1.0, p_ros_neto / factor_sbc)

                for iw in 1:n_wacc
                    w = Float64(wacc_range[iw])
                    d = disc_pow[iw]
                    for im in 1:n_mult
                        mult = Float64(mult_range[im])
                        for ig in 1:n_g
                            g = Float64(g_range[ig])
                            factor_gordon = (1.0 + g) / (w - g)
                            for imc in 1:n_mc
                                # FCF directo ex-SBC (buffer reutilizado sin asignaciones)
                                f_dir_raw = fcf_dir_bruto[imc, ic]
                                for t in 1:n_anios
                                    fcf_dir_adj_buf[t] = f_dir_raw[t] * factor_sbc
                                end
                                vp_d = vp_dir_bruto[imc, iw, ic] * factor_sbc
                                fn_d = fcf_dir_adj_buf[n_anios]

                                # FCF desde Revenue (ya es ex-SBC)
                                f_rev = fcf_rev_adj[imc, ic]
                                vp_r  = vp_rev_adj[imc, iw, ic]
                                fn_r  = f_rev[n_anios]

                                v1 = precio_con_ros_evolutivo(fcf_dir_adj_buf, d, vp_d, fn_d * factor_gordon, deuda, accs, ros_neto_sobre_adj, p_act)
                                v2 = precio_con_ros_evolutivo(fcf_dir_adj_buf, d, vp_d, fn_d * mult,          deuda, accs, ros_neto_sobre_adj, p_act)
                                v3 = precio_con_ros_evolutivo(f_rev,           d, vp_r, fn_r * factor_gordon, deuda, accs, ros_neto_sobre_adj, p_act)
                                v4 = precio_con_ros_evolutivo(f_rev,           d, vp_r, fn_r * mult,          deuda, accs, ros_neto_sobre_adj, p_act)
                                v5 = 0.25 * (v1 + v2 + v3 + v4)

                                tensor[1, imc, ig, im, iw, is, ir, ic] = v1
                                tensor[2, imc, ig, im, iw, is, ir, ic] = v2
                                tensor[3, imc, ig, im, iw, is, ir, ic] = v3
                                tensor[4, imc, ig, im, iw, is, ir, ic] = v4
                                tensor[5, imc, ig, im, iw, is, ir, ic] = v5
                            end
                        end
                    end
                end
            end
        end
    end

    return tensor
end

# ==============================================================================
# 4. EJECUCIÓN Y RESUMEN ESTADÍSTICO
# ==============================================================================
t0 = time()
resultados = simular_multiverso(
    fcfs, revenues, margen_ebit, tasa_impositiva, pct_da, pct_capex_base, pct_delta_wc,
    deuda_neta, acciones, precio_actual,
    mc_range, g_terminal_range, multiplo_range, wacc_range, pct_sbc_range, pct_ros_range, pct_capex_range
)
dt_ms = (time() - t0) * 1000

n_sims = prod(size(resultados)[2:end])
nombres = [
    "DCF FCF (Perpetuity)",
    "DCF FCF (EV/FCF Multiple)",
    "DCF Revenue (Perpetuity)",
    "DCF Revenue (EV/FCF Multiple)",
    "Average (4 models)"
]

# Vector de 5 elementos con la media de todas las simulaciones para cada componente
medias = [mean(@view resultados[k, :, :, :, :, :, :, :]) for k in 1:5]

println(@sprintf("Tensor: %s  |  Simulations/model: %d  |  Time: %.1f ms", string(size(resultados)), n_sims, dt_ms))
println(@sprintf("Market reference price: \$%.2f", precio_actual))
println()
println(
    rpad("Approach", 32),
    lpad("Mean", 9),
    lpad("Median", 9),
    lpad("Std", 8),
    lpad("P10", 8),
    lpad("P90", 8),
    lpad("Min", 8),
    lpad("Max", 9),
    lpad(@sprintf(">\$%.0f", precio_actual), 9)
)
println("-"^100)

for k in 1:5
    if k == 5
        println("-"^100)
    end
    vals = vec(@view resultados[k, :, :, :, :, :, :, :])
    m    = medias[k]
    med  = median(vals)
    sd   = std(vals)
    p10  = quantile(vals, 0.10)
    p90  = quantile(vals, 0.90)
    vmin = minimum(vals)
    vmax = maximum(vals)
    pct_sobre = count(>(precio_actual), vals) / length(vals) * 100

    println(
        rpad(nombres[k], 32),
        lpad(@sprintf("%.2f", m), 9),
        lpad(@sprintf("%.2f", med), 9),
        lpad(@sprintf("%.2f", sd), 8),
        lpad(@sprintf("%.2f", p10), 8),
        lpad(@sprintf("%.2f", p90), 8),
        lpad(@sprintf("%.2f", vmin), 8),
        lpad(@sprintf("%.2f", vmax), 9),
        lpad(@sprintf("%.1f%%", pct_sobre), 9)
    )
end

println()
println("Mean vector (5 components): ", round.(medias, digits = 2))

# ==============================================================================
# 5. HISTOGRAM WITH Plots.jl (Publication-grade scientific style)
# ==============================================================================
vals_avg   = vec(@view resultados[5, :, :, :, :, :, :, :])
mean_avg   = medias[5]
median_avg = median(vals_avg)
p10_avg    = quantile(vals_avg, 0.10)
p90_avg    = quantile(vals_avg, 0.90)
pct_above  = count(>(precio_actual), vals_avg) / length(vals_avg) * 100.0
cdf_market = count(<=(precio_actual), vals_avg) / length(vals_avg) * 100.0
cdf_mean   = count(<=(mean_avg), vals_avg) / length(vals_avg) * 100.0

# Construcción manual de los bins (80 bins) para aplicar escala cromática científica (hawaii)
nbins = 200
vmin, vmax = extrema(vals_avg)
edges = range(vmin, vmax; length = nbins + 1)
step_w = step(edges)
centers = [edges[i] + 0.5 * step_w for i in 1:nbins]
counts = zeros(Int, nbins)
for v in vals_avg
    idx = min(nbins, max(1, floor(Int, (v - vmin) / step_w) + 1))
    counts[idx] += 1
end
if n_sims >= 1_000_000
    counts_plot = counts ./ 1_000_000.0
    y_label_str = "Number of Simulations (millions)"
    n_str       = (n_sims % 1_000_000 == 0) ? @sprintf("%d\\,\\mathrm{M}", div(n_sims, 1_000_000)) : @sprintf("%.2f\\,\\mathrm{M}", n_sims / 1_000_000.0)
else
    counts_plot = counts ./ 1_000.0
    y_label_str = "Number of Simulations (thousands)"
    n_str       = (n_sims % 1_000 == 0) ? @sprintf("%d\\,\\mathrm{k}", div(n_sims, 1_000)) : @sprintf("%.1f\\,\\mathrm{k}", n_sims / 1_000.0)
end

cmin, cmax = 50.0, 120.0             # Precios (USD) donde satura la escala de color
cmap       = cgrad(:Spectral)
bar_colors = [cmap[clamp((x - cmin) / (cmax - cmin), 0.0, 1.0)] for x in centers]
c_market   = RGB(0.80, 0.16, 0.16)   # Rojo científico sólido
c_median   = :black                  # Negro punteado para la mediana
c_p10_90   = :black                  # Negro discontinuo para P10–P90
c_cdf      = RGB(0.00, 0.35, 0.70)   # Azul oscuro científico para la CDF

# Distribución acumulada (% integrado) sobre los bordes de los bins
cdf_x = collect(edges)
cdf_y = vcat(0.0, cumsum(counts) ./ length(vals_avg) .* 100.0)
x_lim = (vmin - 2 * step_w, vmax + 2 * step_w)
x_lim = (40, 140)

p = bar(
    centers, counts_plot;
    bar_width = step_w,
    fillcolor = bar_colors,
    fillalpha = 0.90,
    linecolor = bar_colors,
    linealpha = 0.90,
    linewidth = 0.3,
    label = false,
    xlabel = "Intrinsic Value per Share (USD)",
    ylabel = y_label_str,
    title = latexstring("\\mathrm{DCF\\ Multiverse\\ —\\ Average\\ of\\ 4\\ Models}\\ (N = $(n_str))"),
    fontfamily = "Computer Modern",
    titlefontsize = 17,
    guidefontsize = 16,
    tickfontsize = 13,
    legendfontsize = 11,
    grid = false,
    minorgrid = false,
    framestyle = :axes,
    tick_direction = :in,
    foreground_color_border = :black,
    foreground_color_axis = :black,
    foreground_color_text = :black,
    foreground_color_legend = :black,
    background_color = :white,
    background_color_legend = :white,
    ylims = (0, maximum(counts_plot) * 1.14),
    xlims = x_lim,
    legend = (0.8, 0.42),
    size = (1040, 660),
    dpi = 300,
    left_margin = 6Plots.mm,
    bottom_margin = 6Plots.mm,
    top_margin = 4Plots.mm,
    right_margin = 16Plots.mm
)

vline!(p, [precio_actual];    color = c_market, linestyle = :solid, lw = 2.4, label = "Market")
vline!(p, [mean_avg];         color = :black,   linestyle = :solid, lw = 2.2, label = "Mean")
vline!(p, [median_avg];       color = c_median, linestyle = :dot,   lw = 2.2, label = "Median")
vline!(p, [p10_avg, p90_avg]; color = c_p10_90, linestyle = :dash,  lw = 1.6, label = L"P_{10} - P_{90}")
# Entrada en la leyenda principal para la curva CDF del eje derecho
plot!(p, [NaN], [NaN]; color = c_cdf, linestyle = :solid, lw = 2.4, label = "Cumulative (%)")

# Eje Y duplicado a la derecha con el % integrado de la distribución (CDF)
y2_top = 105.0
p2 = twinx(p)
plot!(
    p2, cdf_x, cdf_y;
    color = c_cdf,
    linestyle = :solid,
    lw = 2.4,
    label = false,
    ylabel = "Cumulative Distribution (%)",
    fontfamily = "Computer Modern",
    guidefontsize = 16,
    tickfontsize = 13,
    grid = false,
    minorgrid = false,
    framestyle = :axes,
    tick_direction = :in,
    foreground_color_border = :black,
    foreground_color_axis = :black,
    foreground_color_text = :black,
    xlims = x_lim,
    ylims = (0, y2_top),
    yticks = 0:20:100
)

# Líneas horizontales de Cumulative (%) para Market y Mean hacia el eje derecho
plot!(p2, [precio_actual, x_lim[2]], [cdf_market, cdf_market]; color = c_market, linestyle = :dash, lw = 1.6, label = false)
scatter!(p2, [precio_actual], [cdf_market]; color = c_market, markerstrokecolor = c_market, markersize = 4.0, label = false)

plot!(p2, [mean_avg, x_lim[2]], [cdf_mean, cdf_mean]; color = :black, linestyle = :dot, lw = 1.8, label = false)
scatter!(p2, [mean_avg], [cdf_mean]; color = :black, markerstrokecolor = :black, markersize = 4.0, label = false)

# Recuadro negro completo y uniforme alrededor del área del plot (sin duplicar ticks)
plot!(
    p2,
    [x_lim[1], x_lim[2], x_lim[2], x_lim[1], x_lim[1]],
    [0.0,      0.0,      y2_top,   y2_top,   0.0];
    color = :black, lw = 5.0, label = false
)

out_png = joinpath(@__DIR__, "DCF_multiverso_hist.png")
savefig(p, out_png)
println()
println("=== Plot Summary (Average of 4 models) ===")
println(@sprintf("Market:   %.1f USD  (CDF = %.1f%%, Above = %.1f%%)", precio_actual, cdf_market, pct_above))
println(@sprintf("Mean:     %.1f USD  (CDF = %.1f%%)", mean_avg, cdf_mean))
println(@sprintf("Median:   %.1f USD", median_avg))
println(@sprintf("P10-P90:  %.1f - %.1f USD", p10_avg, p90_avg))
println("Histogram saved to: ", out_png)
if isinteractive()
    display(p)
end
