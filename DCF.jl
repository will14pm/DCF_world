# Modelo sencillo de Descuento de Flujos de Caja (DCF)
using Printf

"""
Calcula el valor intrínseco por acción de una empresa (todas las cifras en miles de millones / B):
- `fcfs`: vector con el Free Cash Flow proyectado para cada uno de los `n` años (en B)
- `wacc`: tasa de descuento (ej. 0.10 para 10%)
- `g_terminal`: tasa de crecimiento a perpetuidad (ej. 0.03 para 3%)
- `acciones`: número de acciones en circulación (en B, miles de millones)
- `deuda_neta`: deuda total menos caja (en B, opcional, por defecto 0.0)
- `pct_sbc`: porcentaje del FCF que corresponde a SBC y se resta como gasto real (ej. 0.20 para 20%)
- `pct_ros`: porcentaje del FCF destinado a recompras de acciones / ROS (ej. 0.10 para 10%)
- `precio_recompra`: precio de mercado actual para estimar las acciones retiradas por ROS (ej. 60.0)
"""
function valor_por_accion(
    fcfs::AbstractVector{<:Real},
    wacc::Real,
    g_terminal::Real,
    acciones::Real;
    deuda_neta::Real = 0.0,
    pct_sbc::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_ros::Union{Real, AbstractVector{<:Real}} = 0.0,
    precio_recompra::Real = 0.0
)

    @assert !isempty(fcfs) "Debe haber al menos un año de FCF proyectado."
    @assert wacc > g_terminal "El WACC debe ser mayor que la tasa de crecimiento terminal."
    @assert acciones > 0 "El número de acciones debe ser mayor que cero."
    @assert all(0 .<= pct_sbc .< 1) "El porcentaje de SBC debe estar entre 0 y 1."
    @assert all(0 .<= pct_ros .<= 1) "El porcentaje de ROS debe estar entre 0 y 1."

    fcfs_adj = fcfs .* (1 .- pct_sbc)
    n = length(fcfs_adj)

    # 1. Valor presente de los FCF proyectados a n años (ajustados por SBC)
    vp_fcfs = sum(fcfs_adj[t] / (1 + wacc)^t for t in 1:n)

    # 2. Valor terminal (modelo de crecimiento de Gordon) y su valor presente
    valor_terminal = fcfs_adj[end] * (1 + g_terminal) / (wacc - g_terminal)
    vp_terminal = valor_terminal / (1 + wacc)^n

    # 3. Valor de empresa (Enterprise Value) y valor del capital (Equity Value)
    enterprise_value = vp_fcfs + vp_terminal
    equity_value = enterprise_value - deuda_neta

    # 4. Ajuste por recompras de acciones (ROS): sale caja (VP de ROS) y se retiran acciones
    ros = fcfs .* pct_ros
    vp_ros = sum(ros[t] / (1 + wacc)^t for t in 1:n)
    if vp_ros > 0
        @assert precio_recompra > 0 "Para modelar ROS (> 0) debes indicar `precio_recompra > 0`."
        acciones_retiradas = vp_ros / precio_recompra
        acciones_finales = acciones - acciones_retiradas
        @assert acciones_finales > 0 "Las acciones retiradas por ROS superan el total de acciones."
        equity_restante = equity_value - vp_ros
    else
        acciones_finales = acciones
        equity_restante = equity_value
    end

    # 5. Valor por acción
    precio_accion = equity_restante / acciones_finales

    return (
        vp_fcfs = vp_fcfs,
        vp_terminal = vp_terminal,
        enterprise_value = enterprise_value,
        equity_value = equity_restante,
        acciones_finales = acciones_finales,
        valor_por_accion = precio_accion
    )

end

"""
Variación del DCF calculando el valor terminal con un múltiplo de salida EV/FCF:
- `fcfs`: vector con el Free Cash Flow proyectado para cada uno de los `n` años (en B)
- `wacc`: tasa de descuento (ej. 0.10 para 10%)
- `multiplo_ev_fcf`: múltiplo de salida EV/FCF al final del año `n` (ej. 15.0)
- `acciones`: número de acciones en circulación (en B, miles de millones)
- `deuda_neta`: deuda total menos caja (en B, opcional, por defecto 0.0)
- `pct_sbc`: porcentaje del FCF que corresponde a SBC y se resta como gasto real (ej. 0.20 para 20%)
- `pct_ros`: porcentaje del FCF destinado a recompras de acciones / ROS (ej. 0.10 para 10%)
- `precio_recompra`: precio de mercado actual para estimar las acciones retiradas por ROS (ej. 60.0)
"""
function valor_por_accion_multiplo(
    fcfs::AbstractVector{<:Real},
    wacc::Real,
    multiplo_ev_fcf::Real,
    acciones::Real;
    deuda_neta::Real = 0.0,
    pct_sbc::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_ros::Union{Real, AbstractVector{<:Real}} = 0.0,
    precio_recompra::Real = 0.0
)

    @assert !isempty(fcfs) "Debe haber al menos un año de FCF proyectado."
    @assert multiplo_ev_fcf > 0 "El múltiplo de salida EV/FCF debe ser mayor que cero."
    @assert acciones > 0 "El número de acciones debe ser mayor que cero."
    @assert all(0 .<= pct_sbc .< 1) "El porcentaje de SBC debe estar entre 0 y 1."
    @assert all(0 .<= pct_ros .<= 1) "El porcentaje de ROS debe estar entre 0 y 1."

    fcfs_adj = fcfs .* (1 .- pct_sbc)
    n = length(fcfs_adj)

    # 1. Valor presente de los FCF proyectados a n años (ajustados por SBC)
    vp_fcfs = sum(fcfs_adj[t] / (1 + wacc)^t for t in 1:n)

    # 2. Valor terminal por múltiplo de salida EV/FCF y su valor presente
    valor_terminal = fcfs_adj[end] * multiplo_ev_fcf
    vp_terminal = valor_terminal / (1 + wacc)^n

    # 3. Valor de empresa (Enterprise Value) y valor del capital (Equity Value)
    enterprise_value = vp_fcfs + vp_terminal
    equity_value = enterprise_value - deuda_neta

    # 4. Ajuste por recompras de acciones (ROS): sale caja (VP de ROS) y se retiran acciones
    ros = fcfs .* pct_ros
    vp_ros = sum(ros[t] / (1 + wacc)^t for t in 1:n)
    if vp_ros > 0
        @assert precio_recompra > 0 "Para modelar ROS (> 0) debes indicar `precio_recompra > 0`."
        acciones_retiradas = vp_ros / precio_recompra
        acciones_finales = acciones - acciones_retiradas
        @assert acciones_finales > 0 "Las acciones retiradas por ROS superan el total de acciones."
        equity_restante = equity_value - vp_ros
    else
        acciones_finales = acciones
        equity_restante = equity_value
    end

    # 5. Valor por acción
    precio_accion = equity_restante / acciones_finales

    return (
        vp_fcfs = vp_fcfs,
        vp_terminal = vp_terminal,
        enterprise_value = enterprise_value,
        equity_value = equity_restante,
        acciones_finales = acciones_finales,
        valor_por_accion = precio_accion
    )

end

"""
Deriva los FCF proyectados a partir de los ingresos por la vía clásica:
  EBIT  = Revenue * margen_ebit
  NOPAT = EBIT * (1 - tasa_impositiva)
  FCF   = NOPAT + D&A - CapEx - ΔCapital Circulante

Los porcentajes (`margen_ebit`, `pct_da`, `pct_capex`, `pct_delta_wc`) pueden ser
un número fijo (ej. 0.22) o un vector con un valor para cada año.
"""
function fcfs_desde_revenue(
    revenues::AbstractVector{<:Real},
    margen_ebit::Union{Real, AbstractVector{<:Real}},
    tasa_impositiva::Real;
    pct_da::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_capex::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_delta_wc::Union{Real, AbstractVector{<:Real}} = 0.0
)
    @assert !isempty(revenues) "Debe haber al menos un año de Revenue proyectado."
    @assert 0 <= tasa_impositiva < 1 "La tasa impositiva (τ) debe estar entre 0 y 1."

    ebit = revenues .* margen_ebit
    nopat = ebit .* (1 - tasa_impositiva)
    da = revenues .* pct_da
    capex = revenues .* pct_capex
    delta_wc = revenues .* pct_delta_wc

    return nopat .+ da .- capex .- delta_wc
end

"""
Copia del DCF (crecimiento a perpetuidad) a partir del Revenue por la vía clásica.
"""
function valor_por_accion_revenue(
    revenues::AbstractVector{<:Real},
    margen_ebit::Union{Real, AbstractVector{<:Real}},
    tasa_impositiva::Real,
    wacc::Real,
    g_terminal::Real,
    acciones::Real;
    pct_da::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_capex::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_delta_wc::Union{Real, AbstractVector{<:Real}} = 0.0,
    deuda_neta::Real = 0.0,
    pct_sbc::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_ros::Union{Real, AbstractVector{<:Real}} = 0.0,
    precio_recompra::Real = 0.0
)
    fcfs_calc = fcfs_desde_revenue(
        revenues, margen_ebit, tasa_impositiva;
        pct_da = pct_da, pct_capex = pct_capex, pct_delta_wc = pct_delta_wc
    )
    res = valor_por_accion(
        fcfs_calc, wacc, g_terminal, acciones;
        deuda_neta = deuda_neta, pct_sbc = pct_sbc, pct_ros = pct_ros, precio_recompra = precio_recompra
    )
    return merge(res, (fcfs = fcfs_calc .* (1 .- pct_sbc),))
end

"""
Copia del DCF (múltiplo de salida EV/FCF) a partir del Revenue por la vía clásica.
"""
function valor_por_accion_revenue_multiplo(
    revenues::AbstractVector{<:Real},
    margen_ebit::Union{Real, AbstractVector{<:Real}},
    tasa_impositiva::Real,
    wacc::Real,
    multiplo_ev_fcf::Real,
    acciones::Real;
    pct_da::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_capex::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_delta_wc::Union{Real, AbstractVector{<:Real}} = 0.0,
    deuda_neta::Real = 0.0,
    pct_sbc::Union{Real, AbstractVector{<:Real}} = 0.0,
    pct_ros::Union{Real, AbstractVector{<:Real}} = 0.0,
    precio_recompra::Real = 0.0
)
    fcfs_calc = fcfs_desde_revenue(
        revenues, margen_ebit, tasa_impositiva;
        pct_da = pct_da, pct_capex = pct_capex, pct_delta_wc = pct_delta_wc
    )
    res = valor_por_accion_multiplo(
        fcfs_calc, wacc, multiplo_ev_fcf, acciones;
        deuda_neta = deuda_neta, pct_sbc = pct_sbc, pct_ros = pct_ros, precio_recompra = precio_recompra
    )
    return merge(res, (fcfs = fcfs_calc .* (1 .- pct_sbc),))
end

"""
Aplica un ajuste lineal progresivo a una serie proyectada de `n` años:
en el año `t` (de 1 a `n`), multiplica por `1 + mc * (t / n)`.
Por ejemplo, con `n = 5` y `mc = -0.10`: año 1 = -2%, ..., año 4 = -8%, año 5 = -10%.
"""
function aplicar_escenario(serie::AbstractVector{<:Real}, mc::Real)
    n = length(serie)
    return [serie[t] * (1 + mc * (t / n)) for t in 1:n]
end

# --- Datos del modelo (2026E–2030E, puntos medios de la tabla, en B) ---
fcfs = [9.50, 12.86, 14.49, 16.51, 18.515]    # FCF consenso proyectado a 5 años (en B)

waccs = [0.08, 0.10, 0.12]                    # Tasas de descuento a evaluar (8%, 10%, 12%)
g_terminal = 0.03                             # Crecimiento a perpetuidad (3%)
multiplo_ev_fcf = 15.0                        # Múltiplo de salida EV/FCF (15x)
pct_sbc = 0.20                                # SBC como % del FCF a descontar (20%)
pct_ros = 0.10                                # ROS (recompras de acciones) como % del FCF (10%)
precio_recompra = 60.0                        # Precio de mercado actual para las recompras ($)
deuda_neta = 2.9                              # Deuda - Caja (en B)
acciones = 2.0419                             # Acciones en circulación (en B)

# Escenarios bajista y alcista (ajuste progresivo hasta el año n)
mc_min = -0.15                              # Escenario bajista (-10% en el último año)
mc_max =  0.05                              # Escenario alcista (+10% en el último año)

# --- Desde Revenue por la vía clásica (2026E–2030E, en B) ---
revenues = [58.35, 67.65, 77.70, 86.40, 95.25]          # Ingresos estimados (puntos medios, en B)
margen_ebit = [0.137, 0.1575, 0.179, 0.195, 0.200]      # Margen EBIT por año
margen_ebitda = [0.198, 0.206, 0.2115, 0.227, 0.231]    # Margen EBITDA consenso (puntos medios)
tasa_impositiva = 0.23                                  # Tasa efectiva Non-GAAP normalizada (23%)
pct_da = margen_ebitda .- margen_ebit                   # D&A + SBC implícito (Margen EBITDA - Margen EBIT)
pct_capex = 0.03                                       # Supuesto CapEx (% Revenue, no está en tabla)
pct_delta_wc = 0.00                                     # Supuesto ΔCapital Circulante (% Revenue, no está en tabla)

function evaluar_escenario(mc::Real, wacc::Real)
    fcfs_esc = aplicar_escenario(fcfs, mc)
    revs_esc = aplicar_escenario(revenues, mc)

    r_gordon = valor_por_accion(
        fcfs_esc, wacc, g_terminal, acciones;
        deuda_neta = deuda_neta, pct_sbc = pct_sbc, pct_ros = pct_ros, precio_recompra = precio_recompra
    )
    r_multiplo = valor_por_accion_multiplo(
        fcfs_esc, wacc, multiplo_ev_fcf, acciones;
        deuda_neta = deuda_neta, pct_sbc = pct_sbc, pct_ros = pct_ros, precio_recompra = precio_recompra
    )
    r_rev_gordon = valor_por_accion_revenue(
        revs_esc, margen_ebit, tasa_impositiva, wacc, g_terminal, acciones;
        pct_da = pct_da, pct_capex = pct_capex, pct_delta_wc = pct_delta_wc,
        deuda_neta = deuda_neta, pct_sbc = pct_sbc, pct_ros = pct_ros, precio_recompra = precio_recompra
    )
    r_rev_multiplo = valor_por_accion_revenue_multiplo(
        revs_esc, margen_ebit, tasa_impositiva, wacc, multiplo_ev_fcf, acciones;
        pct_da = pct_da, pct_capex = pct_capex, pct_delta_wc = pct_delta_wc,
        deuda_neta = deuda_neta, pct_sbc = pct_sbc, pct_ros = pct_ros, precio_recompra = precio_recompra
    )

    valores = (r_gordon.valor_por_accion, r_multiplo.valor_por_accion, r_rev_gordon.valor_por_accion, r_rev_multiplo.valor_por_accion)
    return (
        fcf_gordon = valores[1],
        fcf_multiplo = valores[2],
        rev_gordon = valores[3],
        rev_multiplo = valores[4],
        media = sum(valores) / length(valores)
    )
end

function imprimir_tabla_wacc(wacc::Real)
    esc_min  = evaluar_escenario(mc_min, wacc)
    esc_base = evaluar_escenario(0.0, wacc)
    esc_max  = evaluar_escenario(mc_max, wacc)

    col_min = @sprintf("Bajista (%+.0f%%)", mc_min * 100)
    col_max = @sprintf("Alcista (%+.0f%%)", mc_max * 100)

    println(@sprintf("=== WACC = %.0f%% ===", wacc * 100))
    println(rpad("Enfoque", 32), lpad(col_min, 16), lpad("Base (0%)", 14), lpad(col_max, 16))
    println("-"^78)
    for (nombre, clave) in [
        ("DCF FCF (Perpetuidad):",         :fcf_gordon),
        ("DCF FCF (Múltiplo EV/FCF):",     :fcf_multiplo),
        ("DCF Revenue (Perpetuidad):",     :rev_gordon),
        ("DCF Revenue (Múltiplo EV/FCF):", :rev_multiplo),
    ]
        println(
            rpad(nombre, 32),
            lpad(@sprintf("%.2f", getfield(esc_min, clave)), 16),
            lpad(@sprintf("%.2f", getfield(esc_base, clave)), 14),
            lpad(@sprintf("%.2f", getfield(esc_max, clave)), 16)
        )
    end
    println("-"^78)
    println(
        rpad("Media (4 enfoques):", 32),
        lpad(@sprintf("%.2f", esc_min.media), 16),
        lpad(@sprintf("%.2f", esc_base.media), 14),
        lpad(@sprintf("%.2f", esc_max.media), 16)
    )
    println()

    return (min = esc_min.media, base = esc_base.media, max = esc_max.media)
end

medias_wacc = [imprimir_tabla_wacc(w) for w in waccs]

media_global_min  = sum(m.min  for m in medias_wacc) / length(medias_wacc)
media_global_base = sum(m.base for m in medias_wacc) / length(medias_wacc)
media_global_max  = sum(m.max  for m in medias_wacc) / length(medias_wacc)

println("="^78)
println(
    rpad("Media global (WACCs y DCF):", 32),
    lpad(@sprintf("%.2f", media_global_min), 16),
    lpad(@sprintf("%.2f", media_global_base), 14),
    lpad(@sprintf("%.2f", media_global_max), 16)
)
