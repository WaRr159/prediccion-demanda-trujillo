import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// El tablero se sirve en el puerto 5173 y la API en el 8080. El proxy hace que
// el navegador vea ambos en el MISMO origen, de modo que la cookie de sesion
// viaja sin configurar CORS. En produccion los dos se sirven detras del mismo
// dominio y este proxy deja de hacer falta.
export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    proxy: {
      '/api': {
        target: 'http://localhost:8080',
        changeOrigin: true,
      },
    },
  },
})
