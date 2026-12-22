using LinearAlgebra
using Plots

c0=50000
cn=50000
ahorro_mensual=300
potenciador_ahorro=0.1
mwr=0.2
t0=2026
edad=27
years=13
v=[c0, t0, edad,cn]

for i in 1:years
    
    for j in 1:12
        global c0 += ahorro_mensual
        global cn += ahorro_mensual
        global c0 *= (1 + mwr/12)
        global edad += 1/12
        global t0 += 1/12
        global v=hcat(v, [c0, t0, edad,cn])
    end 

    global ahorro_mensual *= (1 + potenciador_ahorro)

end

plot(v[3,:], v[1,:]./1000, xlabel="Edad", ylabel="Capital acumulado (k)",label="Invertido")
plot!(v[3,:], v[4,:]./1000, xlabel="Edad", ylabel="Capital acumulado (k)",label="No Invertido")


println("Capital acumulado al final del periodo: ", round(v[1,end]/1000, digits=0)  , "k")