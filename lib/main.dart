import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const MisPreciosApp());
}

class MisPreciosApp extends StatelessWidget {
  const MisPreciosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mis Precios',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const MainNavigationScreen(),
    );
  }
}

class Producto {
  final String id;
  final String codigo;
  final String nombre;
  final int precio;
  final int updatedAt;

  Producto({
    required this.id,
    required this.codigo,
    required this.nombre,
    required this.precio,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'codigo': codigo,
        'nombre': nombre,
        'precio': precio,
        'updatedAt': updatedAt,
      };

  factory Producto.fromJson(Map<String, dynamic> json) => Producto(
        id: (json['id'] ?? '').toString(),
        codigo: (json['codigo'] ?? '').toString(),
        nombre: (json['nombre'] ?? '').toString(),
        precio: (json['precio'] is int)
            ? json['precio']
            : int.tryParse(json['precio'].toString()) ?? 0,
        updatedAt: (json['updatedAt'] is int)
            ? json['updatedAt']
            : int.tryParse(json['updatedAt'].toString()) ?? 0,
      );
}

class ItemVenta {
  final Producto producto;
  int cantidad;

  ItemVenta({required this.producto, this.cantidad = 1});

  int get subtotal => producto.precio * cantidad;
}

class RegistroHistorial {
  final String id;
  final String tipo;
  final String titulo;
  final String detalle;
  final String autor;
  final int timestamp;

  RegistroHistorial({
    required this.id,
    required this.tipo,
    required this.titulo,
    required this.detalle,
    required this.autor,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'tipo': tipo,
        'titulo': titulo,
        'detalle': detalle,
        'autor': autor,
        'timestamp': timestamp,
      };

  factory RegistroHistorial.fromJson(Map<String, dynamic> json) =>
      RegistroHistorial(
        id: (json['id'] ?? '').toString(),
        tipo: (json['tipo'] ?? 'creado').toString(),
        titulo: (json['titulo'] ?? '').toString(),
        detalle: (json['detalle'] ?? '').toString(),
        autor: (json['autor'] ?? 'Local').toString(),
        timestamp: (json['timestamp'] is int)
            ? json['timestamp']
            : int.tryParse(json['timestamp'].toString()) ?? 0,
      );
}

String formatearCOP(int valor) {
  final negativo = valor < 0;
  final str = valor.abs().toString();
  final buffer = StringBuffer();
  for (int i = 0; i < str.length; i++) {
    if (i > 0 && (str.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(str[i]);
  }
  return '${negativo ? '-' : ''}\$ ${buffer.toString()}';
}

String formatearFecha(int ms) {
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  final d = dt.day.toString().padLeft(2, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final y = dt.year;
  final h = dt.hour.toString().padLeft(2, '0');
  final min = dt.minute.toString().padLeft(2, '0');
  return '$d/$m/$y $h:$min';
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _tabActual = 0;

  List<Producto> _productos = [];
  List<RegistroHistorial> _historial = [];
  final List<ItemVenta> _carrito = [];

  bool _cajaAbierta = false;
  int _baseCaja = 0;
  int _ventasTurno = 0;
  int _comprasTurno = 0;
  int _personasTurno = 0;
  int _inicioTurnoMs = 0;

  bool _modoCompartido = false;
  bool _esDueno = true;
  bool _invitadoPuedeEditar = false;
  String _codigoTienda = '';
  String _firebaseUrl = 'https://mis-precios-cf39b-default-rtdb.firebaseio.com';
  String _nombreDispositivo = 'Dueño';

  bool _sincronizando = false;
  String _estadoNube = 'Modo Individual (Solo este teléfono)';
  bool _hayCambiosPendientes = false;

  @override
  void initState() {
    super.initState();
    _cargarTodoLocal();
  }

  Future<void> _cargarTodoLocal() async {
    final prefs = await SharedPreferences.getInstance();

    final prodStr = prefs.getString('productos_v2');
    if (prodStr != null) {
      final List decoded = jsonDecode(prodStr);
      _productos = decoded.map((e) => Producto.fromJson(e)).toList();
    }

    final histStr = prefs.getString('historial_v2');
    if (histStr != null) {
      final List decoded = jsonDecode(histStr);
      _historial = decoded.map((e) => RegistroHistorial.fromJson(e)).toList();
    }

    _cajaAbierta = prefs.getBool('caja_abierta') ?? false;
    _baseCaja = prefs.getInt('base_caja') ?? 0;
    _ventasTurno = prefs.getInt('ventas_turno') ?? 0;
    _comprasTurno = prefs.getInt('compras_turno') ?? 0;
    _personasTurno = prefs.getInt('personas_turno') ?? 0;
    _inicioTurnoMs = prefs.getInt('inicio_turno_ms') ?? 0;

    _modoCompartido = prefs.getBool('modo_compartido') ?? false;
    _esDueno = prefs.getBool('es_dueno') ?? true;
    _invitadoPuedeEditar = prefs.getBool('invitado_puede_editar') ?? false;
    _codigoTienda = prefs.getString('codigo_tienda') ?? '';
    final savedUrl = prefs.getString('firebase_url');
    if (savedUrl != null && savedUrl.trim().isNotEmpty) {
      _firebaseUrl = savedUrl.trim();
    }
    _nombreDispositivo =
        prefs.getString('nombre_dispositivo') ?? (_esDueno ? 'Dueño' : 'Invitado');
    _hayCambiosPendientes = prefs.getBool('cambios_pendientes') ?? false;

    _actualizarTextoEstado();
    if (mounted) setState(() {});

    if (_modoCompartido && _codigoTienda.isNotEmpty) {
      await _sincronizarConNube();
    }
  }

  Future<void> _guardarEstadoCaja() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('caja_abierta', _cajaAbierta);
    await prefs.setInt('base_caja', _baseCaja);
    await prefs.setInt('ventas_turno', _ventasTurno);
    await prefs.setInt('compras_turno', _comprasTurno);
    await prefs.setInt('personas_turno', _personasTurno);
    await prefs.setInt('inicio_turno_ms', _inicioTurnoMs);
  }

  Future<void> _guardarLocal({bool marcarPendiente = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'productos_v2',
      jsonEncode(_productos.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      'historial_v2',
      jsonEncode(_historial.map((e) => e.toJson()).toList()),
    );
    if (marcarPendiente && _modoCompartido) {
      _hayCambiosPendientes = true;
      await prefs.setBool('cambios_pendientes', true);
    }
    _actualizarTextoEstado();
  }

  Future<void> _guardarConfigNube() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('modo_compartido', _modoCompartido);
    await prefs.setBool('es_dueno', _esDueno);
    await prefs.setBool('invitado_puede_editar', _invitadoPuedeEditar);
    await prefs.setString('codigo_tienda', _codigoTienda.trim().toUpperCase());
    await prefs.setString('firebase_url', _firebaseUrl.trim());
    await prefs.setString('nombre_dispositivo', _nombreDispositivo.trim());
    _actualizarTextoEstado();
    if (mounted) setState(() {});
  }

  void _actualizarTextoEstado() {
    if (!_modoCompartido || _codigoTienda.isEmpty) {
      _estadoNube = 'Modo Individual (Local)';
    } else if (_sincronizando) {
      _estadoNube = 'Sincronizando con $_codigoTienda...';
    } else if (_hayCambiosPendientes) {
      _estadoNube = 'Sin internet • Pendiente subir ($_codigoTienda)';
    } else {
      _estadoNube = 'Sincronizado • $_codigoTienda';
    }
  }

  String _urlBaseTienda() {
    var base = _firebaseUrl.trim();
    if (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final tienda = _codigoTienda.trim().toUpperCase();
    return '$base/tiendas/$tienda';
  }

  Future<void> _sincronizarConNube({bool mostrarAviso = false}) async {
    if (!_modoCompartido || _codigoTienda.trim().isEmpty) return;
    if (_sincronizando) return;

    setState(() {
      _sincronizando = true;
      _actualizarTextoEstado();
    });

    try {
      final baseUrl = _urlBaseTienda();
      final res = await http
          .get(Uri.parse('$baseUrl.json'))
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final Map<String, Producto> mapaProductos = {
          for (var p in _productos) p.id: p
        };
        final Map<String, RegistroHistorial> mapaHistorial = {
          for (var h in _historial) h.id: h
        };

        if (data != null && data is Map) {
          if (!_esDueno && data['permisoInvitado'] != null) {
            _invitadoPuedeEditar = data['permisoInvitado'] == true;
          }

          if (data['productos'] != null && data['productos'] is Map) {
            final prodMap = data['productos'] as Map;
            prodMap.forEach((key, val) {
              if (val is Map) {
                final remoto =
                    Producto.fromJson(Map<String, dynamic>.from(val));
                final local = mapaProductos[remoto.id];
                if (local == null || remoto.updatedAt > local.updatedAt) {
                  mapaProductos[remoto.id] = remoto;
                }
              }
            });
          }

          if (data['historial'] != null && data['historial'] is Map) {
            final histMap = data['historial'] as Map;
            histMap.forEach((key, val) {
              if (val is Map) {
                final remoto =
                    RegistroHistorial.fromJson(Map<String, dynamic>.from(val));
                mapaHistorial[remoto.id] = remoto;
              }
            });
          }
        }

        _productos = mapaProductos.values.toList()
          ..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
        _historial = mapaHistorial.values.toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

        final payload = <String, dynamic>{
          'productos': {for (var p in _productos) p.id: p.toJson()},
          'historial': {
            for (var h in _historial.take(150)) h.id: h.toJson()
          },
          if (_esDueno) 'permisoInvitado': _invitadoPuedeEditar,
          'ultimaActualizacion': DateTime.now().millisecondsSinceEpoch,
        };

        final putRes = await http
            .put(
              Uri.parse('$baseUrl.json'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 8));

        if (putRes.statusCode == 200) {
          _hayCambiosPendientes = false;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('cambios_pendientes', false);
          await _guardarLocal(marcarPendiente: false);
          if (mostrarAviso && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Catálogo e historial sincronizados con la nube'),
                backgroundColor: Colors.teal,
              ),
            );
          }
        }
      }
    } catch (_) {
      _hayCambiosPendientes = true;
      if (mostrarAviso && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Sin conexión a internet. Tus cambios quedaron guardados en el teléfono.'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _sincronizando = false;
          _actualizarTextoEstado();
        });
      }
    }
  }
// --- PEGAR PARTE 2 AQUI ---
  bool get _puedeEditarCatalogo {
    if (!_modoCompartido) return true;
    if (_esDueno) return true;
    return _invitadoPuedeEditar;
  }

  void _agregarRegistroHistorial({
    required String tipo,
    required String titulo,
    required String detalle,
  }) {
    final ahora = DateTime.now().millisecondsSinceEpoch;
    final autor = _modoCompartido
        ? '$_nombreDispositivo (${_esDueno ? "Dueño" : "Invitado"})'
        : 'Individual';
    _historial.insert(
      0,
      RegistroHistorial(
        id: '${ahora}_${Random().nextInt(9999)}',
        tipo: tipo,
        titulo: titulo,
        detalle: detalle,
        autor: autor,
        timestamp: ahora,
      ),
    );
  }

  Future<void> _guardarProducto(Producto nuevo, {Producto? anterior}) async {
    final idx = _productos.indexWhere((p) => p.id == nuevo.id);
    if (idx >= 0) {
      _productos[idx] = nuevo;
      if (anterior != null && anterior.precio != nuevo.precio) {
        _agregarRegistroHistorial(
          tipo: 'precio',
          titulo: 'Cambio de precio: ${nuevo.nombre}',
          detalle:
              '${formatearCOP(anterior.precio)} → ${formatearCOP(nuevo.precio)}',
        );
      } else {
        _agregarRegistroHistorial(
          tipo: 'precio',
          titulo: 'Editado: ${nuevo.nombre}',
          detalle: 'Precio: ${formatearCOP(nuevo.precio)}',
        );
      }
    } else {
      _productos.add(nuevo);
      _agregarRegistroHistorial(
        tipo: 'creado',
        titulo: 'Nuevo producto: ${nuevo.nombre}',
        detalle:
            'Precio: ${formatearCOP(nuevo.precio)}${nuevo.codigo.isNotEmpty ? " • Cód: ${nuevo.codigo}" : ""}',
      );
    }

    _productos.sort(
        (a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
    await _guardarLocal(marcarPendiente: true);
    setState(() {});
    _sincronizarConNube();
  }

  Future<void> _eliminarProducto(Producto prod) async {
    _productos.removeWhere((p) => p.id == prod.id);
    _agregarRegistroHistorial(
      tipo: 'eliminado',
      titulo: 'Eliminado: ${prod.nombre}',
      detalle: 'Tenía precio de ${formatearCOP(prod.precio)}',
    );
    await _guardarLocal(marcarPendiente: true);
    setState(() {});
    _sincronizarConNube();
  }

  void _agregarAlCarrito(Producto prod, {int cantidad = 1}) {
    final idx = _carrito.indexWhere((i) => i.producto.id == prod.id);
    if (idx >= 0) {
      _carrito[idx].cantidad += cantidad;
    } else {
      _carrito.add(ItemVenta(producto: prod, cantidad: cantidad));
    }
    setState(() {});
  }

  Future<void> _abrirCajaTurno(int baseInicial) async {
    _cajaAbierta = true;
    _baseCaja = baseInicial;
    _ventasTurno = 0;
    _comprasTurno = 0;
    _personasTurno = 0;
    _inicioTurnoMs = DateTime.now().millisecondsSinceEpoch;
    _carrito.clear();

    _agregarRegistroHistorial(
      tipo: 'creado',
      titulo: 'Apertura de caja',
      detalle: 'Base inicial: ${formatearCOP(baseInicial)}',
    );

    await _guardarEstadoCaja();
    await _guardarLocal(marcarPendiente: true);
    setState(() {});
    _sincronizarConNube();
  }

  Future<void> _registrarCompraGasto(String concepto, int valor) async {
    _comprasTurno += valor;
    _agregarRegistroHistorial(
      tipo: 'eliminado',
      titulo: 'Compra / Gasto en caja: $concepto',
      detalle: 'Valor pagado: ${formatearCOP(valor)}',
    );
    await _guardarEstadoCaja();
    await _guardarLocal(marcarPendiente: true);
    setState(() {});
    _sincronizarConNube();
  }

  Future<void> _finalizarVentaCliente(int totalVenta, int recibido) async {
    final resumenItems = _carrito
        .map((i) => '${i.cantidad}x ${i.producto.nombre}')
        .join(', ');
    final devuelta = recibido > 0 ? recibido - totalVenta : 0;

    if (_cajaAbierta) {
      _ventasTurno += totalVenta;
      _personasTurno += 1;
      await _guardarEstadoCaja();
    }

    _agregarRegistroHistorial(
      tipo: 'venta',
      titulo: 'Venta a Cliente • ${formatearCOP(totalVenta)}',
      detalle: recibido > 0
          ? '$resumenItems (Pagó: ${formatearCOP(recibido)} • Devuelta: ${formatearCOP(devuelta)})'
          : resumenItems,
    );

    _carrito.clear();
    await _guardarLocal(marcarPendiente: true);
    setState(() {});
    _sincronizarConNube();
  }

  Future<void> _cerrarCajaTurno() async {
    final gananciaNeta = _ventasTurno - _comprasTurno;
    final efectivoEnCaja = _baseCaja + gananciaNeta;

    _agregarRegistroHistorial(
      tipo: 'venta',
      titulo: 'Cierre de caja • Ganancia: ${formatearCOP(gananciaNeta)}',
      detalle:
          'Clientes: $_personasTurno • Ventas: ${formatearCOP(_ventasTurno)} • Compras: ${formatearCOP(_comprasTurno)} • Base: ${formatearCOP(_baseCaja)} • Total en caja: ${formatearCOP(efectivoEnCaja)}',
    );

    _cajaAbierta = false;
    _baseCaja = 0;
    _ventasTurno = 0;
    _comprasTurno = 0;
    _personasTurno = 0;
    _carrito.clear();

    await _guardarEstadoCaja();
    await _guardarLocal(marcarPendiente: true);
    setState(() {});
    _sincronizarConNube();
  }

  @override
  Widget build(BuildContext context) {
    final pantallas = [
      CatalogoTab(
        productos: _productos,
        puedeEditar: _puedeEditarCatalogo,
        estadoNube: _estadoNube,
        sincronizando: _sincronizando,
        onSincronizar: () => _sincronizarConNube(mostrarAviso: true),
        onGuardarProducto: _guardarProducto,
        onEliminarProducto: _eliminarProducto,
        onAgregarAlCarrito: (prod) {
          _agregarAlCarrito(prod);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${prod.nombre} agregado a Clientes'),
              duration: const Duration(seconds: 1),
            ),
          );
        },
      ),
      CajeroTab(
        productos: _productos,
        carrito: _carrito,
        cajaAbierta: _cajaAbierta,
        baseCaja: _baseCaja,
        ventasTurno: _ventasTurno,
        comprasTurno: _comprasTurno,
        personasTurno: _personasTurno,
        onAbrirCaja: _abrirCajaTurno,
        onRegistrarCompra: _registrarCompraGasto,
        onCerrarCaja: _cerrarCajaTurno,
        onAgregarProducto: _agregarAlCarrito,
        onCambiarCantidad: (index, delta) {
          setState(() {
            _carrito[index].cantidad += delta;
            if (_carrito[index].cantidad <= 0) {
              _carrito.removeAt(index);
            }
          });
        },
        onVaciarCarrito: () {
          setState(() {
            _carrito.clear();
          });
        },
        onCerrarVenta: _finalizarVentaCliente,
      ),
      HistorialTab(
        historial: _historial,
        onLimpiarHistorial: () async {
          _historial.clear();
          await _guardarLocal(marcarPendiente: true);
          setState(() {});
          _sincronizarConNube();
        },
      ),
      NubeCopiaTab(
        modoCompartido: _modoCompartido,
        esDueno: _esDueno,
        invitadoPuedeEditar: _invitadoPuedeEditar,
        codigoTienda: _codigoTienda,
        firebaseUrl: _firebaseUrl,
        nombreDispositivo: _nombreDispositivo,
        estadoNube: _estadoNube,
        sincronizando: _sincronizando,
        productos: _productos,
        onActualizarConfig: ({
          required bool compartido,
          required bool dueno,
          required bool invitadoEdita,
          required String codigo,
          required String url,
          required String nombre,
        }) async {
          _modoCompartido = compartido;
          _esDueno = dueno;
          _invitadoPuedeEditar = invitadoEdita;
          _codigoTienda = codigo.trim().toUpperCase();
          _firebaseUrl = url.trim();
          _nombreDispositivo = nombre.trim();
          await _guardarConfigNube();
          if (_modoCompartido && _codigoTienda.isNotEmpty) {
            await _sincronizarConNube(mostrarAviso: true);
          }
        },
        onSincronizarAhora: () => _sincronizarConNube(mostrarAviso: true),
        onImportarBackup: (List<Producto> importados) async {
          for (final p in importados) {
            final idx = _productos.indexWhere((e) => e.id == p.id);
            if (idx >= 0) {
              _productos[idx] = p;
            } else {
              _productos.add(p);
            }
          }
          _agregarRegistroHistorial(
            tipo: 'creado',
            titulo: 'Copia restaurada (${importados.length} productos)',
            detalle: 'Importación desde archivo de respaldo',
          );
          await _guardarLocal(marcarPendiente: true);
          setState(() {});
          _sincronizarConNube();
        },
      ),
    ];

    return Scaffold(
      body: pantallas[_tabActual],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabActual,
        onDestinationSelected: (idx) => setState(() => _tabActual = idx),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Catálogo',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _carrito.isNotEmpty,
              label: Text('${_carrito.length}'),
              child: const Icon(Icons.point_of_sale_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _carrito.isNotEmpty,
              label: Text('${_carrito.length}'),
              child: const Icon(Icons.point_of_sale),
            ),
            label: 'Cajero',
          ),
          const NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'Historial',
          ),
          const NavigationDestination(
            icon: Icon(Icons.cloud_sync_outlined),
            selectedIcon: Icon(Icons.cloud_sync),
            label: 'Nube / Copia',
          ),
        ],
      ),
    );
  }
}

class CatalogoTab extends StatefulWidget {
  final List<Producto> productos;
  final bool puedeEditar;
  final String estadoNube;
  final bool sincronizando;
  final VoidCallback onSincronizar;
  final Future<void> Function(Producto nuevo, {Producto? anterior})
      onGuardarProducto;
  final Future<void> Function(Producto prod) onEliminarProducto;
  final void Function(Producto prod) onAgregarAlCarrito;

  const CatalogoTab({
    super.key,
    required this.productos,
    required this.puedeEditar,
    required this.estadoNube,
    required this.sincronizando,
    required this.onSincronizar,
    required this.onGuardarProducto,
    required this.onEliminarProducto,
    required this.onAgregarAlCarrito,
  });

  @override
  State<CatalogoTab> createState() => _CatalogoTabState();
}

class _CatalogoTabState extends State<CatalogoTab> {
  String _busqueda = '';

  Future<void> _consultarPrecioPorEscaner() async {
    final codigo = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const EscanerScreen()),
    );
    if (codigo == null || codigo.isEmpty || !mounted) return;

    final existente = widget.productos
        .where((p) => p.codigo.toLowerCase() == codigo.toLowerCase())
        .toList();

    if (existente.isNotEmpty) {
      final prod = existente.first;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.price_check, color: Colors.teal),
              SizedBox(width: 8),
              Text('Consulta de precio'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                prod.nombre,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              if (prod.codigo.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('Código: ${prod.codigo}',
                    style: const TextStyle(color: Colors.grey)),
              ],
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  formatearCOP(prod.precio),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Colors.teal,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cerrar'),
            ),
            if (widget.puedeEditar)
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _mostrarDialogoProducto(producto: prod);
                },
                child: const Text('Editar'),
              ),
            FilledButton.icon(
              onPressed: () {
                widget.onAgregarAlCarrito(prod);
                Navigator.pop(ctx);
              },
              icon: const Icon(Icons.add_shopping_cart),
              label: const Text('Agregar a Clientes'),
            ),
          ],
        ),
      );
    } else {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Producto no registrado'),
          content: Text('El código $codigo aún no está en tu catálogo.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cerrar'),
            ),
            if (widget.puedeEditar)
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _mostrarDialogoProducto(codigoInicial: codigo);
                },
                icon: const Icon(Icons.add),
                label: const Text('Crear ahora'),
              ),
          ],
        ),
      );
    }
  }
// --- PEGAR PARTE 3 AQUI ---
  void _mostrarDialogoProducto({Producto? producto, String codigoInicial = ''}) {
    final nombreCtrl = TextEditingController(text: producto?.nombre ?? '');
    final precioCtrl = TextEditingController(
        text: producto != null ? producto.precio.toString() : '');
    final codigoCtrl =
        TextEditingController(text: producto?.codigo ?? codigoInicial);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(producto == null ? 'Nuevo Producto' : 'Editar Producto'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nombreCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre del producto *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: precioCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Precio en pesos (COP) *',
                  prefixText: '\$ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: codigoCtrl,
                decoration: InputDecoration(
                  labelText: 'Código de barras (opcional)',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: 'Escanear código',
                    icon: const Icon(Icons.qr_code_scanner, color: Colors.teal),
                    onPressed: () async {
                      final escaneado = await Navigator.push<String>(
                        ctx,
                        MaterialPageRoute(
                            builder: (_) => const EscanerScreen()),
                      );
                      if (escaneado != null && escaneado.isNotEmpty) {
                        codigoCtrl.text = escaneado;
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final nombre = nombreCtrl.text.trim();
              final precio = int.tryParse(precioCtrl.text.trim()) ?? 0;
              if (nombre.isEmpty || precio <= 0) return;

              final nuevo = Producto(
                id: producto?.id ??
                    '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}',
                codigo: codigoCtrl.text.trim(),
                nombre: nombre,
                precio: precio,
                updatedAt: DateTime.now().millisecondsSinceEpoch,
              );
              widget.onGuardarProducto(nuevo, anterior: producto);
              Navigator.pop(ctx);
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtrados = widget.productos.where((p) {
      final q = _busqueda.toLowerCase();
      return p.nombre.toLowerCase().contains(q) ||
          p.codigo.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis Precios'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        actions: [
          FilledButton.tonalIcon(
            onPressed: _consultarPrecioPorEscaner,
            icon: const Icon(Icons.qr_code_scanner, size: 18),
            label: const Text('Consultar'),
          ),
          IconButton(
            tooltip: 'Sincronizar',
            icon: widget.sincronizando
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
            onPressed: widget.onSincronizar,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.teal.shade50,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Icon(
                  widget.puedeEditar ? Icons.verified_user : Icons.visibility,
                  size: 16,
                  color: Colors.teal.shade800,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${widget.estadoNube} • ${widget.productos.length} productos',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.teal.shade900,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: TextField(
              onChanged: (v) => setState(() => _busqueda = v),
              decoration: InputDecoration(
                hintText: 'Buscar por nombre o código...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Expanded(
            child: filtrados.isEmpty
                ? Center(
                    child: Text(
                      widget.productos.isEmpty
                          ? 'Aún no tienes productos.\nToca "+ Nuevo" para agregar el primero.'
                          : 'No se encontraron productos con "$_busqueda"',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.separated(
                    itemCount: filtrados.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final prod = filtrados[i];
                      return ListTile(
                        title: Text(
                          prod.nombre,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: prod.codigo.isNotEmpty
                            ? Text('Cód: ${prod.codigo}')
                            : null,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              formatearCOP(prod.precio),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.teal,
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              tooltip: 'Agregar a Caja',
                              icon: const Icon(Icons.add_shopping_cart,
                                  color: Colors.teal),
                              onPressed: () => widget.onAgregarAlCarrito(prod),
                            ),
                            if (widget.puedeEditar)
                              PopupMenuButton<String>(
                                onSelected: (op) {
                                  if (op == 'editar') {
                                    _mostrarDialogoProducto(producto: prod);
                                  } else if (op == 'eliminar') {
                                    widget.onEliminarProducto(prod);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'editar',
                                    child: Text('Editar precio/nombre'),
                                  ),
                                  PopupMenuItem(
                                    value: 'eliminar',
                                    child: Text('Eliminar',
                                        style: TextStyle(color: Colors.red)),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: widget.puedeEditar
          ? FloatingActionButton.extended(
              onPressed: () => _mostrarDialogoProducto(),
              icon: const Icon(Icons.add),
              label: const Text('Nuevo'),
            )
          : null,
    );
  }
}

class CajeroTab extends StatefulWidget {
  final List<Producto> productos;
  final List<ItemVenta> carrito;
  final bool cajaAbierta;
  final int baseCaja;
  final int ventasTurno;
  final int comprasTurno;
  final int personasTurno;
  final Future<void> Function(int baseInicial) onAbrirCaja;
  final Future<void> Function(String concepto, int valor) onRegistrarCompra;
  final Future<void> Function() onCerrarCaja;
  final void Function(Producto prod, {int cantidad}) onAgregarProducto;
  final void Function(int index, int delta) onCambiarCantidad;
  final VoidCallback onVaciarCarrito;
  final Future<void> Function(int totalVenta, int recibido) onCerrarVenta;

  const CajeroTab({
    super.key,
    required this.productos,
    required this.carrito,
    required this.cajaAbierta,
    required this.baseCaja,
    required this.ventasTurno,
    required this.comprasTurno,
    required this.personasTurno,
    required this.onAbrirCaja,
    required this.onRegistrarCompra,
    required this.onCerrarCaja,
    required this.onAgregarProducto,
    required this.onCambiarCantidad,
    required this.onVaciarCarrito,
    required this.onCerrarVenta,
  });

  @override
  State<CajeroTab> createState() => _CajeroTabState();
}

class _CajeroTabState extends State<CajeroTab> {
  final TextEditingController _busquedaRapidaCtrl = TextEditingController();
  final TextEditingController _pagoRecibidoCtrl = TextEditingController();
  String _filtroRapido = '';

  int get _totalCuenta =>
      widget.carrito.fold(0, (suma, item) => suma + item.subtotal);

  void _mostrarDialogoAbrirCaja() {
    final baseCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Comenzar turno / Abrir caja'),
        content: TextField(
          controller: baseCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Base inicial en caja (opcional)',
            hintText: 'Ej. 50000',
            prefixText: '\$ ',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final base = int.tryParse(baseCtrl.text.trim()) ?? 0;
              await widget.onAbrirCaja(base);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            icon: const Icon(Icons.play_arrow),
            label: const Text('Comenzar'),
          ),
        ],
      ),
    );
  }

  void _mostrarDialogoCompraGasto() {
    final conceptoCtrl = TextEditingController();
    final valorCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Registrar compra / gasto'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: conceptoCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: '¿Qué compraste o pagaste?',
                hintText: 'Ej. Surtido gaseosas, bolsas, domicilio',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: valorCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Valor pagado',
                prefixText: '\$ ',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () async {
              final concepto = conceptoCtrl.text.trim().isEmpty
                  ? 'Compra / Gasto'
                  : conceptoCtrl.text.trim();
              final valor = int.tryParse(valorCtrl.text.trim()) ?? 0;
              if (valor <= 0) return;
              await widget.onRegistrarCompra(concepto, valor);
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                        'Compra registrada: ${formatearCOP(valor)} ($concepto)'),
                    backgroundColor: Colors.orange.shade800,
                  ),
                );
              }
            },
            child: const Text('Guardar compra'),
          ),
        ],
      ),
    );
  }

  void _mostrarDialogoFinalizarCaja() {
    final ganancia = widget.ventasTurno - widget.comprasTurno;
    final totalEfectivo = widget.baseCaja + ganancia;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.summarize, color: Colors.teal),
            SizedBox(width: 8),
            Text('Resumen del turno'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _filaResumen('Personas que vinieron:', '${widget.personasTurno}',
                negrita: true),
            const Divider(),
            _filaResumen('Base inicial:', formatearCOP(widget.baseCaja)),
            _filaResumen('Total ventas:', formatearCOP(widget.ventasTurno),
                color: Colors.green.shade700),
            _filaResumen('Total compras:', formatearCOP(widget.comprasTurno),
                color: Colors.red.shade700),
            const Divider(),
            _filaResumen('Ganancia (Ventas - Compras):', formatearCOP(ganancia),
                negrita: true,
                color: ganancia >= 0
                    ? Colors.teal.shade800
                    : Colors.red.shade800),
            const SizedBox(height: 6),
            _filaResumen(
                'Total efectivo en cajón:', formatearCOP(totalEfectivo),
                negrita: true),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Seguir en turno'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () async {
              await widget.onCerrarCaja();
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Turno finalizado y guardado en el Historial'),
                    backgroundColor: Colors.teal,
                  ),
                );
              }
            },
            icon: const Icon(Icons.stop_circle),
            label: const Text('Finalizar caja'),
          ),
        ],
      ),
    );
  }

  Widget _filaResumen(String etiqueta, String valor,
      {bool negrita = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(etiqueta,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: negrita ? FontWeight.bold : FontWeight.normal)),
          Text(valor,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: negrita ? FontWeight.bold : FontWeight.w600,
                  color: color)),
        ],
      ),
    );
  }
// --- PEGAR PARTE 4 AQUI ---
  Future<void> _escanearParaCaja() async {
    final codigo = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const EscanerScreen()),
    );
    if (codigo == null || codigo.isEmpty || !mounted) return;

    final encontrados = widget.productos
        .where((p) => p.codigo.toLowerCase() == codigo.toLowerCase())
        .toList();

    if (encontrados.isNotEmpty) {
      widget.onAgregarProducto(encontrados.first);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Código $codigo no está en el catálogo')),
      );
    }
  }

  void _agregarProductoManualRapido() {
    final nombreCtrl = TextEditingController();
    final precioCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cobro rápido (sin guardar en catálogo)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nombreCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Descripción (ej. Pan, Bolsa)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: precioCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Valor en pesos',
                prefixText: '\$ ',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final nombre = nombreCtrl.text.trim().isEmpty
                  ? 'Varios'
                  : nombreCtrl.text.trim();
              final precio = int.tryParse(precioCtrl.text.trim()) ?? 0;
              if (precio <= 0) return;

              widget.onAgregarProducto(
                Producto(
                  id: 'temp_${DateTime.now().millisecondsSinceEpoch}',
                  codigo: '',
                  nombre: nombre,
                  precio: precio,
                  updatedAt: DateTime.now().millisecondsSinceEpoch,
                ),
              );
              Navigator.pop(ctx);
            },
            child: const Text('Agregar a cuenta'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _totalCuenta;
    final recibido = int.tryParse(_pagoRecibidoCtrl.text.trim()) ?? 0;
    final devuelta = recibido - total;
    final gananciaActual = widget.ventasTurno - widget.comprasTurno;

    final sugerencias = _filtroRapido.isEmpty
        ? <Producto>[]
        : widget.productos
            .where((p) =>
                p.nombre.toLowerCase().contains(_filtroRapido.toLowerCase()) ||
                p.codigo.toLowerCase().contains(_filtroRapido.toLowerCase()))
            .take(5)
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Clientes'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        actions: [
          if (!widget.cajaAbierta)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilledButton.icon(
                onPressed: _mostrarDialogoAbrirCaja,
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('Comenzar'),
              ),
            )
          else ...[
            IconButton(
              tooltip: 'Registrar compra/gasto',
              icon: const Icon(Icons.shopping_bag_outlined),
              onPressed: _mostrarDialogoCompraGasto,
            ),
            IconButton(
              tooltip: 'Finalizar caja y ver resumen',
              icon: const Icon(Icons.stop_circle, color: Colors.red),
              onPressed: _mostrarDialogoFinalizarCaja,
            ),
          ],
          IconButton(
            tooltip: 'Cobro rápido manual',
            icon: const Icon(Icons.flash_on),
            onPressed: _agregarProductoManualRapido,
          ),
          IconButton(
            tooltip: 'Escanear producto',
            icon: const Icon(Icons.qr_code_scanner),
            onPressed: _escanearParaCaja,
          ),
          if (widget.carrito.isNotEmpty)
            IconButton(
              tooltip: 'Limpiar cuenta',
              icon: const Icon(Icons.delete_sweep, color: Colors.red),
              onPressed: () {
                widget.onVaciarCarrito();
                _pagoRecibidoCtrl.clear();
                setState(() {});
              },
            ),
        ],
      ),
      body: Column(
        children: [
          if (widget.cajaAbierta)
            Container(
              width: double.infinity,
              color: Colors.teal.shade50,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Clientes: ${widget.personasTurno} • Ventas: ${formatearCOP(widget.ventasTurno)}',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.teal.shade900),
                  ),
                  Text(
                    'Ganancia: ${formatearCOP(gananciaActual)}',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: gananciaActual >= 0
                            ? Colors.green.shade800
                            : Colors.red.shade800),
                  ),
                ],
              ),
            )
          else
            InkWell(
              onTap: _mostrarDialogoAbrirCaja,
              child: Container(
                width: double.infinity,
                color: Colors.amber.shade100,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, size: 16, color: Colors.brown),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Caja cerrada • Toca "Comenzar" arriba para contar ventas, compras y clientes del turno.',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.brown),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: TextField(
              controller: _busquedaRapidaCtrl,
              onChanged: (v) => setState(() => _filtroRapido = v),
              decoration: InputDecoration(
                hintText: 'Escribir producto para agregar...',
                prefixIcon: const Icon(Icons.add_circle_outline),
                suffixIcon: _filtroRapido.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _busquedaRapidaCtrl.clear();
                          setState(() => _filtroRapido = '');
                        },
                      )
                    : null,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          if (sugerencias.isNotEmpty)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.teal.shade200),
              ),
              child: Column(
                children: sugerencias
                    .map(
                      (p) => ListTile(
                        dense: true,
                        title: Text(p.nombre,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        trailing: Text(formatearCOP(p.precio),
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.teal)),
                        onTap: () {
                          widget.onAgregarProducto(p);
                          _busquedaRapidaCtrl.clear();
                          setState(() => _filtroRapido = '');
                        },
                      ),
                    )
                    .toList(),
              ),
            ),
          Container(
            color: Colors.grey.shade200,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: const Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text('Producto',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
                Expanded(
                  flex: 2,
                  child: Text('Precio',
                      textAlign: TextAlign.right,
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
                Expanded(
                  flex: 3,
                  child: Text('Cant.',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
                Expanded(
                  flex: 3,
                  child: Text('Subtotal',
                      textAlign: TextAlign.right,
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              ],
            ),
          ),
          Expanded(
            child: widget.carrito.isEmpty
                ? const Center(
                    child: Text(
                      'Cuenta vacía.\nBusca un producto arriba o escanéalo para cobrar.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.separated(
                    itemCount: widget.carrito.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final item = widget.carrito[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: Text(
                                item.producto.nombre,
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w500),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                formatearCOP(item.producto.precio),
                                textAlign: TextAlign.right,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  InkWell(
                                    onTap: () =>
                                        widget.onCambiarCantidad(i, -1),
                                    child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Icon(Icons.remove_circle_outline,
                                          size: 20, color: Colors.red),
                                    ),
                                  ),
                                  Text(
                                    '${item.cantidad}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14),
                                  ),
                                  InkWell(
                                    onTap: () => widget.onCambiarCantidad(i, 1),
                                    child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Icon(Icons.add_circle_outline,
                                          size: 20, color: Colors.teal),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text(
                                formatearCOP(item.subtotal),
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              border: Border(top: BorderSide(color: Colors.grey.shade300)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'TOTAL A PAGAR:',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      formatearCOP(total),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Colors.teal,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _pagoRecibidoCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Cliente paga con',
                          prefixText: '\$ ',
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: recibido == 0
                              ? Colors.white
                              : (devuelta >= 0
                                  ? Colors.green.shade50
                                  : Colors.red.shade50),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: recibido == 0
                                ? Colors.grey.shade400
                                : (devuelta >= 0 ? Colors.green : Colors.red),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              recibido == 0
                                  ? 'Devuelta'
                                  : (devuelta >= 0 ? 'Devuelta' : 'Falta'),
                              style: const TextStyle(fontSize: 11),
                            ),
                            Text(
                              recibido == 0
                                  ? '\$ 0'
                                  : formatearCOP(devuelta.abs()),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: recibido == 0
                                    ? Colors.black87
                                    : (devuelta >= 0
                                        ? Colors.green.shade800
                                        : Colors.red.shade800),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: widget.carrito.isEmpty
                        ? null
                        : () async {
                            await widget.onCerrarVenta(total, recibido);
                            _pagoRecibidoCtrl.clear();
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Venta registrada. Listo para el siguiente cliente'),
                                  backgroundColor: Colors.teal,
                                ),
                              );
                            }
                          },
                    icon: const Icon(Icons.check_circle),
                    label: const Text('Cobrar venta'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class HistorialTab extends StatelessWidget {
  final List<RegistroHistorial> historial;
  final VoidCallback onLimpiarHistorial;

  const HistorialTab({
    super.key,
    required this.historial,
    required this.onLimpiarHistorial,
  });

  IconData _iconoPorTipo(String tipo) {
    switch (tipo) {
      case 'venta':
        return Icons.point_of_sale;
      case 'precio':
        return Icons.edit_note;
      case 'eliminado':
        return Icons.delete_outline;
      default:
        return Icons.add_box_outlined;
    }
  }

  Color _colorPorTipo(String tipo) {
    switch (tipo) {
      case 'venta':
        return Colors.green;
      case 'precio':
        return Colors.orange;
      case 'eliminado':
        return Colors.red;
      default:
        return Colors.teal;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historial'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        actions: [
          if (historial.isNotEmpty)
            IconButton(
              tooltip: 'Borrar historial',
              icon: const Icon(Icons.delete_forever),
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('¿Borrar historial?'),
                    content: const Text(
                        'Se eliminará la lista de movimientos registrados.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancelar'),
                      ),
                      FilledButton(
                        onPressed: () {
                          onLimpiarHistorial();
                          Navigator.pop(ctx);
                        },
                        child: const Text('Borrar'),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
      body: historial.isEmpty
          ? const Center(
              child: Text(
                'Aún no hay movimientos registrados.\nAquí aparecerán tus ventas, cierres de caja y cambios de precio.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            )
          : ListView.separated(
              itemCount: historial.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final item = historial[i];
                final color = _colorPorTipo(item.tipo);
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color.withOpacity(0.15),
                    child: Icon(_iconoPorTipo(item.tipo), color: color),
                  ),
                  title: Text(
                    item.titulo,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${item.detalle}\n${formatearFecha(item.timestamp)} • ${item.autor}',
                  ),
                  isThreeLine: true,
                );
              },
            ),
    );
  }
}

class NubeCopiaTab extends StatefulWidget {
  final bool modoCompartido;
  final bool esDueno;
  final bool invitadoPuedeEditar;
  final String codigoTienda;
  final String firebaseUrl;
  final String nombreDispositivo;
  final String estadoNube;
  final bool sincronizando;
  final List<Producto> productos;
  final Future<void> Function({
    required bool compartido,
    required bool dueno,
    required bool invitadoEdita,
    required String codigo,
    required String url,
    required String nombre,
  }) onActualizarConfig;
  final VoidCallback onSincronizarAhora;
  final Future<void> Function(List<Producto> importados) onImportarBackup;

  const NubeCopiaTab({
    super.key,
    required this.modoCompartido,
    required this.esDueno,
    required this.invitadoPuedeEditar,
    required this.codigoTienda,
    required this.firebaseUrl,
    required this.nombreDispositivo,
    required this.estadoNube,
    required this.sincronizando,
    required this.productos,
    required this.onActualizarConfig,
    required this.onSincronizarAhora,
    required this.onImportarBackup,
  });

  @override
  State<NubeCopiaTab> createState() => _NubeCopiaTabState();
}

class _NubeCopiaTabState extends State<NubeCopiaTab> {
  late bool _compartido;
  late bool _esDueno;
  late bool _invitadoEdita;
  late TextEditingController _codigoCtrl;
  late TextEditingController _urlCtrl;
  late TextEditingController _nombreCtrl;
  Map<String, String> _archivosGuardados = {};

  @override
  void initState() {
    super.initState();
    _compartido = widget.modoCompartido;
    _esDueno = widget.esDueno;
    _invitadoEdita = widget.invitadoPuedeEditar;
    _codigoCtrl = TextEditingController(text: widget.codigoTienda);
    _urlCtrl = TextEditingController(text: widget.firebaseUrl);
    _nombreCtrl = TextEditingController(text: widget.nombreDispositivo);
    _cargarArchivosGuardados();
  }

  Future<void> _cargarArchivosGuardados() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('archivos_tiendas_v1');
    if (raw != null) {
      final decoded = Map<String, dynamic>.from(jsonDecode(raw));
      _archivosGuardados =
          decoded.map((k, v) => MapEntry(k, v.toString()));
      if (mounted) setState(() {});
    }
  }

  Future<void> _persistirArchivosGuardados() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'archivos_tiendas_v1', jsonEncode(_archivosGuardados));
  }

  void _mostrarGuardarArchivoTienda() {
    final nombreArchivoCtrl = TextEditingController(
      text: _codigoCtrl.text.trim().isNotEmpty
          ? _codigoCtrl.text.trim()
          : 'Mi Tienda',
    );
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Guardar productos en archivo'),
        content: TextField(
          controller: nombreArchivoCtrl,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nombre de la tienda o archivo',
            hintText: 'Ej. Tienda Principal, Surtido Centro',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () async {
              final nombre = nombreArchivoCtrl.text.trim();
              if (nombre.isEmpty) return;
              final jsonStr = jsonEncode(
                  widget.productos.map((e) => e.toJson()).toList());
              _archivosGuardados[nombre] = jsonStr;
              await _persistirArchivosGuardados();
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                setState(() {});
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                        'Guardado "$nombre" (${widget.productos.length} productos)'),
                    backgroundColor: Colors.teal,
                  ),
                );
              }
            },
            icon: const Icon(Icons.save),
            label: const Text('Guardar archivo'),
          ),
        ],
      ),
    );
  }

  void _generarCodigoTienda() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random();
    final sufijo =
        List.generate(4, (_) => chars[rnd.nextInt(chars.length)]).join();
    setState(() {
      _codigoCtrl.text = 'TIENDA-$sufijo';
    });
  }

  void _exportarBackupTexto() {
    final jsonStr = jsonEncode(widget.productos.map((e) => e.toJson()).toList());
    Clipboard.setData(ClipboardData(text: jsonStr));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
            'Copia copiada al portapapeles. Pégalo en WhatsApp o Notas para compartirlo.'),
        backgroundColor: Colors.teal,
      ),
    );
  }

  void _mostrarImportarBackup() {
    final ctrl = TextEditingController();
    final nombreNuevoArchivoCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Importar productos de otra tienda'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nombreNuevoArchivoCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Guardar también como archivo (opcional)',
                  hintText: 'Ej. Tienda Norte',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: 'Pega aquí el código exportado de la otra tienda...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                final rawText = ctrl.text.trim();
                final List decoded = jsonDecode(rawText);
                final lista =
                    decoded.map((e) => Producto.fromJson(e)).toList();

                final nombreArch = nombreNuevoArchivoCtrl.text.trim();
                if (nombreArch.isNotEmpty) {
                  _archivosGuardados[nombreArch] = rawText;
                  await _persistirArchivosGuardados();
                }

                await widget.onImportarBackup(lista);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content:
                          Text('Se importaron ${lista.length} productos'),
                      backgroundColor: Colors.teal,
                    ),
                  );
                }
              } catch (_) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('El texto pegado no es un archivo válido'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            },
            child: const Text('Importar'),
          ),
        ],
      ),
    );
  }
// --- PEGAR BLOQUE 2 AQUI ---
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nube y Archivos por Tienda'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Mis archivos de productos (por tienda)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Guarda tu catálogo actual en un archivo o importa el de otra tienda para tener varios separados.',
                    style: TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _mostrarGuardarArchivoTienda,
                          icon: const Icon(Icons.save_alt, size: 18),
                          label: const Text('Guardar actual'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _mostrarImportarBackup,
                          icon: const Icon(Icons.file_upload, size: 18),
                          label: const Text('Importar otro'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _exportarBackupTexto,
                      icon: const Icon(Icons.share, size: 18),
                      label: const Text('Copiar texto para enviar a otra tienda'),
                    ),
                  ),
                  if (_archivosGuardados.isNotEmpty) ...[
                    const Divider(height: 20),
                    const Text(
                      'Archivos guardados en este teléfono:',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    ..._archivosGuardados.entries.map((entry) {
                      int cant = 0;
                      try {
                        cant = (jsonDecode(entry.value) as List).length;
                      } catch (_) {}
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading:
                            const Icon(Icons.folder_special, color: Colors.teal),
                        title: Text(entry.key,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('$cant productos guardados'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () async {
                                final List decoded = jsonDecode(entry.value);
                                final lista = decoded
                                    .map((e) => Producto.fromJson(e))
                                    .toList();
                                await widget.onImportarBackup(lista);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                          'Cargado archivo "${entry.key}" ($cant productos)'),
                                      backgroundColor: Colors.teal,
                                    ),
                                  );
                                }
                              },
                              child: const Text('Cargar'),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: Colors.red, size: 20),
                              onPressed: () async {
                                _archivosGuardados.remove(entry.key);
                                await _persistirArchivosGuardados();
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sincronización en la nube',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.phone_android),
                        label: Text('Individual'),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.cloud_sync),
                        label: Text('Compartido'),
                      ),
                    ],
                    selected: {_compartido},
                    onSelectionChanged: (sel) =>
                        setState(() => _compartido = sel.first),
                  ),
                  if (_compartido) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Tu perfil en esta tienda:',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.admin_panel_settings),
                          label: Text('Soy el Dueño'),
                        ),
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.person_outline),
                          label: Text('Soy Invitado'),
                        ),
                      ],
                      selected: {_esDueno},
                      onSelectionChanged: (sel) =>
                          setState(() => _esDueno = sel.first),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _nombreCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tu nombre (para el historial)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _codigoCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Código de tienda (ej. TIENDA-4829)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (_esDueno) ...[
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: _generarCodigoTienda,
                            child: const Text('Generar'),
                          ),
                        ],
                      ],
                    ),
                    if (_esDueno) ...[
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                            'Permitir que los invitados agreguen o cambien precios'),
                        subtitle: Text(_invitadoEdita
                            ? 'Activado: ambos pueden editar productos'
                            : 'Desactivado: el invitado solo puede consultar y cobrar'),
                        value: _invitadoEdita,
                        onChanged: (v) => setState(() => _invitadoEdita = v),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: _urlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Enlace Firebase Realtime Database',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => widget.onActualizarConfig(
                        compartido: _compartido,
                        dueno: _esDueno,
                        invitadoEdita: _invitadoEdita,
                        codigo: _codigoCtrl.text,
                        url: _urlCtrl.text,
                        nombre: _nombreCtrl.text,
                      ),
                      icon: const Icon(Icons.save),
                      label: const Text('Guardar configuración'),
                    ),
                  ),
                  if (_compartido) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: widget.sincronizando
                            ? null
                            : widget.onSincronizarAhora,
                        icon: const Icon(Icons.sync),
                        label: Text(widget.estadoNube),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class EscanerScreen extends StatefulWidget {
  const EscanerScreen({super.key});

  @override
  State<EscanerScreen> createState() => _EscanerScreenState();
}

class _EscanerScreenState extends State<EscanerScreen> {
  bool _detectado = false;
  late final MobileScannerController _controller;

  @override
  void initState() {
    super.initState();
    _controller = MobileScannerController(
      formats: const [
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.upcA,
        BarcodeFormat.upcE,
        BarcodeFormat.code128,
        BarcodeFormat.code39,
        BarcodeFormat.itf,
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Escanear código de barras')),
      body: MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          if (_detectado) return;
          final barcodes = capture.barcodes;
          if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
            _detectado = true;
            Navigator.pop(context, barcodes.first.rawValue!);
          }
        },
      ),
    );
  }
}
// --- PEGAR TRAMO B AQUI ---
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nube y Copia de Seguridad'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Modo de trabajo',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.phone_android),
                        label: Text('Individual'),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.cloud_sync),
                        label: Text('Compartido'),
                      ),
                    ],
                    selected: {_compartido},
                    onSelectionChanged: (sel) =>
                        setState(() => _compartido = sel.first),
                  ),
                  if (_compartido) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Tu perfil en esta tienda:',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: true,
                          icon: Icon(Icons.admin_panel_settings),
                          label: Text('Soy el Dueño'),
                        ),
                        ButtonSegment(
                          value: false,
                          icon: Icon(Icons.person_outline),
                          label: Text('Soy Invitado'),
                        ),
                      ],
                      selected: {_esDueno},
                      onSelectionChanged: (sel) =>
                          setState(() => _esDueno = sel.first),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _nombreCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tu nombre (para el historial)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _codigoCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Código de tienda (ej. TIENDA-4829)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (_esDueno) ...[
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: _generarCodigoTienda,
                            child: const Text('Generar'),
                          ),
                        ],
                      ],
                    ),
                    if (_esDueno) ...[
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                            'Permitir que los invitados agreguen o cambien precios'),
                        subtitle: Text(_invitadoEdita
                            ? 'Activado: ambos pueden editar productos'
                            : 'Desactivado: el invitado solo puede consultar y cobrar'),
                        value: _invitadoEdita,
                        onChanged: (v) => setState(() => _invitadoEdita = v),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: _urlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Enlace Firebase Realtime Database',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => widget.onActualizarConfig(
                        compartido: _compartido,
                        dueno: _esDueno,
                        invitadoEdita: _invitadoEdita,
                        codigo: _codigoCtrl.text,
                        url: _urlCtrl.text,
                        nombre: _nombreCtrl.text,
                      ),
                      icon: const Icon(Icons.save),
                      label: const Text('Guardar configuración'),
                    ),
                  ),
                  if (_compartido) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: widget.sincronizando
                            ? null
                            : widget.onSincronizarAhora,
                        icon: const Icon(Icons.sync),
                        label: Text(widget.estadoNube),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Copia de seguridad local',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Exporta todos tus productos en texto para guardarlos en WhatsApp o Notas y restaurarlos en cualquier teléfono.',
                    style: TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _exportarBackupTexto,
                          icon: const Icon(Icons.copy),
                          label: const Text('Exportar copia'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _mostrarImportarBackup,
                          icon: const Icon(Icons.restore),
                          label: const Text('Restaurar'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class EscanerScreen extends StatefulWidget {
  const EscanerScreen({super.key});

  @override
  State<EscanerScreen> createState() => _EscanerScreenState();
}

class _EscanerScreenState extends State<EscanerScreen> {
  bool _detectado = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Escanear código de barras')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_detectado) return;
          final barcodes = capture.barcodes;
          if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
            _detectado = true;
            Navigator.pop(context, barcodes.first.rawValue!);
          }
        },
      ),
    );
  }
}
