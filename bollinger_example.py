import matplotlib.pyplot as plt
import matplotlib.dates as mdates
import pandas as pd
import numpy as np

# Semilla fija para reproducibilidad
np.random.seed(101)
N = 200
dates = pd.date_range(end='2026-09-25', periods=N, freq='B')

# Simulación con cambios de régimen y colas pesadas (T-Student)
dt = 1/252
mu = 0.15
vol = np.where(np.linspace(0, 1, N) < 0.5, 0.25, 0.40)
shocks = np.random.standard_t(df=4, size=N)

returns = mu * dt + vol * np.sqrt(dt) * shocks / np.std(shocks)
prices = 110 * np.exp(np.cumsum(returns))

high = prices * (1 + np.abs(np.random.normal(0, 0.008, N)))
low = prices * (1 - np.abs(np.random.normal(0, 0.008, N)))
open_p = low + (high - low) * np.random.uniform(0.1, 0.9, N)
close_p = low + (high - low) * np.random.uniform(0.1, 0.9, N)

df = pd.DataFrame({'Open': open_p, 'High': high, 'Low': low, 'Close': close_p}, index=dates)

# Indicadores
df['SMA20'] = df['Close'].rolling(20).mean()
df['STD20'] = df['Close'].rolling(20).std(ddof=1)
df['Z'] = (df['Close'] - df['SMA20']) / df['STD20']

# Alphas empíricos (ventana de 50 días)
win = 50
df['alpha_up'] = df['Z'].rolling(win).quantile(0.975)
df['alpha_down'] = -df['Z'].rolling(win).quantile(0.025)

df['Upper_std'] = df['SMA20'] + 2 * df['STD20']
df['Lower_std'] = df['SMA20'] - 2 * df['STD20']

df['Upper_calib'] = df['SMA20'] + df['alpha_up'] * df['STD20']
df['Lower_calib'] = df['SMA20'] - df['alpha_down'] * df['STD20']

df_plot = df.tail(100).copy()

fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(12, 8), sharex=True, gridspec_kw={'height_ratios': [2.3, 1]}, dpi=120)

# 1. Velas y Bandas
up = df_plot[df_plot['Close'] >= df_plot['Open']]
down = df_plot[df_plot['Close'] < df_plot['Open']]

ax1.vlines(up.index, up['Low'], up['High'], color='#26a69a', linewidth=1)
ax1.bar(up.index, up['Close'] - up['Open'], 0.6, bottom=up['Open'], color='#26a69a', edgecolor='#26a69a')

ax1.vlines(down.index, down['Low'], down['High'], color='#ef5350', linewidth=1)
ax1.bar(down.index, down['Open'] - down['Close'], 0.6, bottom=down['Close'], color='#ef5350', edgecolor='#ef5350')

ax1.plot(df_plot.index, df_plot['SMA20'], label='SMA 20', color='#2962FF', linewidth=1.5)
ax1.plot(df_plot.index, df_plot['Upper_std'], label='BB Estándar (2σ)', color='#787B86', linestyle='--', linewidth=1.2)
ax1.plot(df_plot.index, df_plot['Lower_std'], color='#787B86', linestyle='--', linewidth=1.2)

ax1.plot(df_plot.index, df_plot['Upper_calib'], label='BB Calibradas Empíricamente (95%)', color='#FF6D00', linestyle='-', linewidth=1.6)
ax1.plot(df_plot.index, df_plot['Lower_calib'], color='#FF6D00', linestyle='-', linewidth=1.6)

ax1.set_title('NVIDIA — BB Estándar (2σ) vs. BB Calibradas Empíricamente', fontsize=13, fontweight='bold')
ax1.set_ylabel('Precio ($)', fontsize=11)
ax1.grid(True, linestyle=':', alpha=0.6)
ax1.legend(loc='upper left', frameon=True, facecolor='white')

# 2. Dinamismo de Alphas
ax2.plot(df_plot.index, df_plot['alpha_up'], label=r'$\alpha_{up}$ (Cola Superior - Percentil 97.5%)', color='#2E7D32', linewidth=2)
ax2.plot(df_plot.index, df_plot['alpha_down'], label=r'$\alpha_{down}$ (Cola Inferior - Percentil 2.5%)', color='#C62828', linewidth=2)
ax2.axhline(y=2.0, color='#787B86', linestyle='--', label=r'Teórico Gaussiano ($\alpha = 2.0$)', linewidth=1.2)

ax2.set_title(r'Dinamismo Temporal de $\alpha_{up}$ y $\alpha_{down}$', fontsize=12, fontweight='bold')
ax2.set_xlabel('Fecha', fontsize=11)
ax2.set_ylabel(r'Multiplicador ($\alpha$)', fontsize=11)
ax2.grid(True, linestyle=':', alpha=0.6)
ax2.legend(loc='upper left', frameon=True, facecolor='white')
ax2.xaxis.set_major_formatter(mdates.DateFormatter('%b %Y'))

plt.tight_layout()
plt.savefig('grafico_definitivo_bb.png')
plt.show()