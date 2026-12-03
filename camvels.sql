DROP DATABASE IF EXISTS camvels;
CREATE DATABASE camvels CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE camvels;
SET NAMES utf8mb4;
SET CHARACTER SET utf8mb4;

CREATE TABLE usuarios (
    id INT AUTO_INCREMENT PRIMARY KEY,
    usuario VARCHAR(50) UNIQUE NOT NULL,
    nombre VARCHAR(100) NOT NULL,
    password VARCHAR(100) NOT NULL,
    rol ENUM('admin', 'almacen', 'supervisor') NOT NULL DEFAULT 'almacen',
    INDEX idx_usuario (usuario),
    INDEX idx_rol (rol)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE categorias (
    id INT AUTO_INCREMENT PRIMARY KEY,
    nombre VARCHAR(100) NOT NULL UNIQUE,
    descripcion TEXT,
    INDEX idx_nombre (nombre)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE proveedores (
    id INT AUTO_INCREMENT PRIMARY KEY,
    ruc VARCHAR(20) UNIQUE NOT NULL,
    nombre VARCHAR(200) NOT NULL,
    direccion TEXT,
    telefono VARCHAR(20),
    email VARCHAR(100),
    INDEX idx_ruc (ruc),
    INDEX idx_nombre (nombre)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE productos (
    id INT AUTO_INCREMENT PRIMARY KEY,
    codigo VARCHAR(50) UNIQUE NOT NULL,
    nombre VARCHAR(200) NOT NULL,
    categoria VARCHAR(100) NOT NULL,
    stock INT NOT NULL DEFAULT 0,
    stock_buen_estado INT DEFAULT 0,
    stock_mal_estado INT DEFAULT 0,
    minimo INT NOT NULL DEFAULT 0,
    precio DECIMAL(10,2) NOT NULL,
    estado ENUM('buen_estado', 'mal_estado') NOT NULL DEFAULT 'buen_estado',
    proveedor_id INT NULL,
    INDEX idx_codigo (codigo),
    INDEX idx_nombre (nombre),
    INDEX idx_categoria (categoria),
    INDEX idx_stock (stock),
    INDEX idx_minimo (minimo),
    INDEX idx_estado (estado),
    INDEX idx_producto_proveedor (proveedor_id),
    FOREIGN KEY (proveedor_id) REFERENCES proveedores(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE movimientos (
    id INT AUTO_INCREMENT PRIMARY KEY,
    fecha TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    tipo ENUM('ENTRADA', 'SALIDA', 'AJUSTE') NOT NULL,
    producto_id INT NOT NULL,
    cantidad INT NOT NULL,
    usuario_id INT NOT NULL,
    observaciones TEXT,
    FOREIGN KEY (producto_id) REFERENCES productos(id) ON DELETE CASCADE,
    FOREIGN KEY (usuario_id) REFERENCES usuarios(id) ON DELETE CASCADE,
    INDEX idx_fecha (fecha),
    INDEX idx_tipo (tipo),
    INDEX idx_producto (producto_id),
    INDEX idx_usuario (usuario_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
-- Vista de productos con stock bajo
CREATE VIEW productos_stock_bajo AS
SELECT p.*, 
       (p.minimo - p.stock) as cantidad_faltante,
       CASE 
           WHEN p.stock = 0 THEN 'CRÍTICO'
           WHEN p.stock <= (p.minimo * 0.5) THEN 'MUY BAJO'
           ELSE 'BAJO'
       END as nivel_alerta
FROM productos p
WHERE p.stock <= p.minimo;

CREATE VIEW productos_mal_estado AS
SELECT p.*,
       ROUND((p.stock_mal_estado / NULLIF(p.stock, 0)) * 100, 2) as porcentaje_mal_estado
FROM productos p
WHERE p.stock_mal_estado > 0 OR p.estado = 'mal_estado';

CREATE VIEW movimientos_recientes AS
SELECT 
    m.id,
    m.fecha,
    m.tipo,
    p.codigo,
    p.nombre as producto,
    m.cantidad,
    u.nombre as usuario,
    m.observaciones
FROM movimientos m
INNER JOIN productos p ON m.producto_id = p.id
INNER JOIN usuarios u ON m.usuario_id = u.id
ORDER BY m.fecha DESC
LIMIT 100;

CREATE VIEW resumen_movimientos AS
SELECT 
    tipo,
    DATE(fecha) as fecha,
    COUNT(*) as total_movimientos,
    SUM(cantidad) as cantidad_total
FROM movimientos
GROUP BY tipo, DATE(fecha)
ORDER BY fecha DESC, tipo;

CREATE VIEW productos_mas_movidos AS
SELECT 
    p.id,
    p.codigo,
    p.nombre,
    p.categoria,
    COUNT(DISTINCT DATE(m.fecha)) as dias_con_movimiento,
    SUM(CASE WHEN m.tipo = 'ENTRADA' THEN m.cantidad ELSE 0 END) as total_entradas,
    SUM(CASE WHEN m.tipo = 'SALIDA' THEN m.cantidad ELSE 0 END) as total_salidas,
    SUM(CASE WHEN m.tipo = 'AJUSTE' THEN ABS(m.cantidad) ELSE 0 END) as total_ajustes,
    COUNT(*) as total_movimientos
FROM productos p
INNER JOIN movimientos m ON p.id = m.producto_id
GROUP BY p.id, p.codigo, p.nombre, p.categoria
ORDER BY total_movimientos DESC;

CREATE VIEW inventario_valorado AS
SELECT 
    p.categoria,
    COUNT(*) as total_productos,
    SUM(p.stock) as stock_total,
    SUM(p.stock_buen_estado) as stock_bueno,
    SUM(p.stock_mal_estado) as stock_malo,
    SUM(p.stock * p.precio) as valor_inventario,
    AVG(p.precio) as precio_promedio
FROM productos p
GROUP BY p.categoria
ORDER BY valor_inventario DESC;

CREATE VIEW productos_sin_movimiento AS
SELECT 
    p.id,
    p.codigo,
    p.nombre,
    p.categoria,
    p.stock,
    MAX(DATE(m.fecha)) as fecha_ultimo_movimiento,
    DATEDIFF(CURRENT_DATE, MAX(DATE(m.fecha))) as dias_sin_movimiento
FROM productos p
LEFT JOIN movimientos m ON p.id = m.producto_id
GROUP BY p.id, p.codigo, p.nombre, p.categoria, p.stock
HAVING fecha_ultimo_movimiento IS NULL 
    OR DATEDIFF(CURRENT_DATE, fecha_ultimo_movimiento) > 90
ORDER BY dias_sin_movimiento DESC;

-- ===================================================================
-- TRIGGERS
-- ===================================================================

-- Trigger para actualizar stock total automáticamente
DELIMITER //
CREATE TRIGGER actualizar_stock_total
BEFORE UPDATE ON productos
FOR EACH ROW
BEGIN
    SET NEW.stock = NEW.stock_buen_estado + NEW.stock_mal_estado;
END//
DELIMITER ;


-- ===================================================================
-- FUNCIONES
-- ===================================================================

DELIMITER //
CREATE FUNCTION dias_desde_ultima_salida(producto_id INT)
RETURNS INT
READS SQL DATA
DETERMINISTIC
BEGIN
    DECLARE dias INT DEFAULT 0;
    SELECT DATEDIFF(CURRENT_DATE, MAX(DATE(m.fecha))) INTO dias
    FROM movimientos m
    WHERE m.producto_id = producto_id AND m.tipo = 'SALIDA';
    RETURN IFNULL(dias, 999);
END//
DELIMITER ;

DELIMITER //
CREATE FUNCTION dias_desde_ultima_entrada(producto_id INT)
RETURNS INT
READS SQL DATA
DETERMINISTIC
BEGIN
    DECLARE dias INT DEFAULT 0;
    SELECT DATEDIFF(CURRENT_DATE, MAX(DATE(m.fecha))) INTO dias
    FROM movimientos m
    WHERE m.producto_id = producto_id AND m.tipo = 'ENTRADA';
    RETURN IFNULL(dias, 999);
END//
DELIMITER ;

-- ===================================================================
-- ÍNDICES ADICIONALES
-- ===================================================================

-- Índices compuestos para mejorar consultas frecuentes
CREATE INDEX idx_producto_categoria ON productos(categoria);
CREATE INDEX idx_movimiento_fecha_tipo ON movimientos(fecha, tipo);
CREATE INDEX idx_movimiento_producto_fecha ON movimientos(producto_id, fecha);

-- ===================================================================
-- VERIFICACIÓN DE DATOS
-- ===================================================================

-- Verificar datos insertados
SELECT '=== RESUMEN DE DATOS INSERTADOS ===' as info;

SELECT 'Usuarios:' as info, COUNT(*) as total FROM usuarios;
SELECT 'Categorías:' as info, COUNT(*) as total FROM categorias;
SELECT 'Proveedores:' as info, COUNT(*) as total FROM proveedores;
SELECT 'Productos:' as info, COUNT(*) as total FROM productos;
SELECT 'Movimientos:' as info, COUNT(*) as total FROM movimientos;

SELECT '' as separador;

SELECT 'Productos por categoría:' as info;
SELECT categoria, COUNT(*) as cantidad, SUM(stock) as stock_total 
FROM productos 
GROUP BY categoria 
ORDER BY cantidad DESC;

SELECT 'Productos con stock bajo:' as info;
SELECT codigo, nombre, categoria, stock, minimo, cantidad_faltante, nivel_alerta
FROM productos_stock_bajo
ORDER BY cantidad_faltante DESC
LIMIT 10;

SELECT 'Productos en mal estado:' as info;
SELECT codigo, nombre, stock_mal_estado, stock, porcentaje_mal_estado
FROM productos_mal_estado
ORDER BY stock_mal_estado DESC;

SELECT 'Movimientos por tipo:' as info;
SELECT tipo, COUNT(*) as cantidad, SUM(cantidad) as cantidad_total
FROM movimientos
GROUP BY tipo
ORDER BY cantidad DESC;

SELECT 'Top 5 productos más movidos:' as info;
SELECT nombre, total_movimientos, total_entradas, total_salidas
FROM productos_mas_movidos
LIMIT 5;

SELECT '=== BASE DE DATOS DE INVENTARIO ===' as info;
