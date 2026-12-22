# ============================================================================
#  Monte Carlo "bola de nieve": capital inicial + aportes mensuales + retornos
#  aleatorios extraídos de la distribución histórica del S&P 500.
#
#  Paquetes:  ] add Distributions Plots CSV DataFrames
# ============================================================================

using Random, Statistics, Printf, Dates
using Distributions
using Plots
using CSV, DataFrames

# ----------------------------- PARÁMETROS -----------------------------------
const C0          = 60_000     # capital inicial (€)
const APORTE      = 500.0        # aporte mensual (€), al final de cada mes
const ANOS        = 14           # horizonte M (años)
const N_UNIV      = 100_000       # número de universos
const R_ANUAL_DET = 0.08         # rentabilidad anual del caso determinista
const INFLACION   = 0.0          # inflación anual para deflactar (0 = nominal; p.ej. 0.025)
const MODELO      = :lognormal   # :lognormal | :normal | :bootstrap | :bloques
const BLOQUE      = 12           # longitud de bloque (meses) para :bloques
const CSV_PATH    = "sp500tr_mensual.csv"  # CSV con columnas Date y Close / Adj Close
const SEMILLA     = 1234

# Parámetros por defecto si no hay CSV (orientativos, S&P 500 total return
# nominal largo plazo: ~10 %/año, volatilidad ~15 %/año). Sustitúyelos por el fit.
const MU_SIMPLE_DEF  = 0.0085    # media del retorno simple mensual
const SIG_SIMPLE_DEF = 0.043     # desviación típica mensual
const MU_LOG_DEF     = MU_SIMPLE_DEF - SIG_SIMPLE_DEF^2 / 2
const SIG_LOG_DEF    = SIG_SIMPLE_DEF

# ----------------------------- DATOS ----------------------------------------
"""
Lee un CSV de precios (diario o mensual, p.ej. descargado de Yahoo Finance para
^SP500TR), se queda con el último precio de cada mes y devuelve los retornos
simples mensuales.
"""
function cargar_retornos(path)
    df = CSV.read(path, DataFrame; missingstring = ["null", "NA", ""])
    col = "Adj Close" in names(df) ? "Adj Close" : "Close"
    dropmissing!(df, [:Date, Symbol(col)])
    eltype(df.Date) <: Date || (df.Date = Date.(string.(df.Date)))
    sort!(df, :Date)
    df.ym = yearmonth.(df.Date)
    g = combine(groupby(df, :ym), col => last => :P)   # precio de cierre de mes
    p = Float64.(g.P)
    r = p[2:end] ./ p[1:end-1] .- 1
    @info @sprintf("Datos: %d meses (%s – %s). Media mensual %.3f %%, σ mensual %.3f %%",
                   length(r), string(first(df.Date)), string(last(df.Date)),
                   100mean(r), 100std(r))
    return r
end

# ----------------------------- GENERADOR DE RETORNOS -------------------------
"""
Devuelve una matriz R (meses × N) de retornos simples mensuales.
Cada columna es un universo.
"""
function generar_retornos(rng, modelo, r_hist, meses, N; bloque = 12)
    R = Matrix{Float64}(undef, meses, N)

    if modelo == :normal
        d = r_hist === nothing ? Normal(MU_SIMPLE_DEF, SIG_SIMPLE_DEF) : fit(Normal, r_hist)
        rand!(rng, d, R)
        clamp!(R, -0.99, Inf)                 # la normal simple puede dar < -100 %

    elseif modelo == :lognormal
        d = r_hist === nothing ? Normal(MU_LOG_DEF, SIG_LOG_DEF) : fit(Normal, log1p.(r_hist))
        rand!(rng, d, R)                      # log-retornos ~ Normal
        R .= expm1.(R)                        # -> retornos simples (siempre > -100 %)

    elseif modelo == :bootstrap
        r_hist === nothing && error("El bootstrap necesita datos históricos (CSV_PATH).")
        T = length(r_hist)
        @inbounds for j in 1:N, i in 1:meses
            R[i, j] = r_hist[rand(rng, 1:T)]
        end

    elseif modelo == :bloques
        r_hist === nothing && error("El bootstrap por bloques necesita datos históricos (CSV_PATH).")
        T = length(r_hist)
        @inbounds for j in 1:N
            i = 1
            while i <= meses
                s = rand(rng, 1:T-bloque+1)   # inicio de un tramo histórico real
                for k in 0:bloque-1
                    i > meses && break
                    R[i, j] = r_hist[s+k]
                    i += 1
                end
            end
        end
    else
        error("Modelo desconocido: $modelo")
    end
    return R
end

# ----------------------------- SIMULACIÓN -----------------------------------
"""
C[k+1] = C[k]·(1 + r_k) + aporte. Devuelve la matriz de trayectorias (meses+1 × N).
"""
function simular(C0, aporte, R)
    meses, N = size(R)
    C = Matrix{Float64}(undef, meses + 1, N)
    @inbounds for j in 1:N
        c = C0
        C[1, j] = c
        for i in 1:meses
            c = c * (1 + R[i, j]) + aporte
            C[i+1, j] = c
        end
    end
    return C
end

fmt(x) = @sprintf("%14.0f €", x)

# ----------------------------- MAIN -----------------------------------------
function main()
    rng   = MersenneTwister(SEMILLA)
    meses = 12 * ANOS

    r_hist = if isfile(CSV_PATH)
        cargar_retornos(CSV_PATH)
    else
        @warn "No se encontró $CSV_PATH: se usan parámetros por defecto (solo modelos paramétricos)."
        nothing
    end

    # --- Caso determinista (tasa mensual efectiva equivalente al 8 % anual) ---
    r_m  = (1 + R_ANUAL_DET)^(1 / 12) - 1
    Cdet = simular(C0, APORTE, fill(r_m, meses, 1))[:, 1]
    analitico = C0 * (1 + r_m)^meses + APORTE * ((1 + r_m)^meses - 1) / r_m   # comprobación

    # --- Monte Carlo ---
    R = generar_retornos(rng, MODELO, r_hist, meses, N_UNIV; bloque = BLOQUE)
    C = simular(C0, APORTE, R)

    # --- Deflactar a euros de hoy (opcional) ---
    if INFLACION > 0
        deflactor = (1 + INFLACION) .^ (-(0:meses) ./ 12)
        C    .*= deflactor
        Cdet .*= deflactor
    end

    Cf       = C[end, :]
    aportado = C0 + APORTE * meses
    cagr     = vec(prod(1 .+ R; dims = 1)) .^ (12 / meses) .- 1   # rentabilidad anualizada del mercado en cada universo
    ps       = [0.05, 0.25, 0.50, 0.75, 0.95]
    q        = quantile(Cf, ps)

    println("\n=========== RESULTADOS ($(MODELO), $(N_UNIV) universos, $(ANOS) años) ===========")
    INFLACION > 0 && @printf("(Valores en euros de hoy, inflación %.1f %%/año)\n", 100INFLACION)
    println("Total aportado            ", fmt(aportado))
    println("Determinista (8 %)        ", fmt(Cdet[end]), "   [analítico nominal: ", fmt(analitico), "]")
    println("Media                     ", fmt(mean(Cf)))
    println("Mediana                   ", fmt(median(Cf)))
    println("Desviación típica         ", fmt(std(Cf)))
    for (p, v) in zip(ps, q)
        @printf("Percentil %2d             %s\n", round(Int, 100p), fmt(v))
    end
    @printf("P(capital final < aportado)   %.2f %%\n", 100mean(Cf .< aportado))
    @printf("Rentab. anualizada mercado: mediana %.2f %%, P5 %.2f %%, P95 %.2f %%\n",
            100median(cagr), 100quantile(cagr, 0.05), 100quantile(cagr, 0.95))

    # --- Histograma del capital final (escala log: la distribución es muy asimétrica) ---
    bins = 10 .^ range(log10(minimum(Cf)), log10(maximum(Cf)); length = 80)
    h = histogram(Cf ./ 1e3; bins = bins ./ 1e3, xscale = :log10, normalize = :pdf,
                  label = "", alpha = 0.6, xlabel = "Capital final (k€, escala log)",
                  ylabel = "densidad", title = "Capital tras $(ANOS) años – $(MODELO)")
    vline!(h, [median(Cf)] ./ 1e3; lw = 2, label = "mediana")
    vline!(h, [Cdet[end]] ./ 1e3; lw = 2, ls = :dash, label = "determinista 8 %")
    vline!(h, [aportado] ./ 1e3; lw = 2, ls = :dot, label = "aportado")
    savefig(h, "histograma_capital_final.png")

    # --- Abanico de trayectorias (percentiles mes a mes) ---
    Q = permutedims(reduce(hcat, [quantile(view(C, i, :), ps) for i in axes(C, 1)])) ./ 1e3
    t = (0:meses) ./ 12
    f = plot(t, Q[:, 1]; fillrange = Q[:, 5], fillalpha = 0.15, lw = 0, label = "P5–P95",
             xlabel = "años", ylabel = "capital (k€)", title = "Bola de nieve: $(N_UNIV) universos",
             legend = :topleft)
    plot!(f, t, Q[:, 2]; fillrange = Q[:, 4], fillalpha = 0.3, lw = 0, label = "P25–P75")
    plot!(f, t, Q[:, 3]; lw = 2.5, label = "mediana")
    for j in 1:8                                                     # algunos universos sueltos
        plot!(f, t, C[:, j] ./ 1e3; lw = 0.7, alpha = 0.5, label = "")
    end
    plot!(f, t, Cdet ./ 1e3; lw = 2, ls = :dash, color = :black, label = "determinista 8 %")
    plot!(f, t, (C0 .+ APORTE .* (0:meses)) ./ 1e3; lw = 2, ls = :dot, color = :gray, label = "aportado")
    savefig(f, "abanico_trayectorias.png")

    println("\nFiguras guardadas: histograma_capital_final.png, abanico_trayectorias.png")
    return C, R
end

C, R = main()