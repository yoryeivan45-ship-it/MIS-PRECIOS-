import 'dart:convert';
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

// ============================================================================
// MODELOS DE DATOS
// ============================================================================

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
  final String tipo; // 'creado', 'precio', 'eliminado', 'venta'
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

// ============================================================================
// FORMATEADOR DE PESOS COLOMBIANOS ($ 12.500)
// ============================================================================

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

// ============================================================================
// PANTALLA PRINCIPAL CON 4 PESTAÑAS Y SINCRONIZACIÓN OFFLINE-FIRST
// ============================================================================

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _tabActual = 0;

  // Datos principales
  List<Producto> _productos = [];
  List<RegistroHistorial> _historial = [];
  final List<ItemVenta> _carrito = [];
  int _numeroCliente = 1;

  // Configuración de nube y roles
  bool _modoCompartido = false;
  bool _esDueno = true;
  bool _invitadoPuedeEditar = false;
  String _codigoTienda = '';
  String _firebaseUrl = 'https://mis-precios-cf39b-default-rtdb.firebaseio.com';
  String _nombreDispositivo = 'Dueño';

  // Estado de red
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
    _numeroCliente = prefs.getInt('numero_cliente') ?? 1;

    _actualizarTextoEstado();
    if (mounted) setState(() {});

    if (_modoCompartido && _codigoTienda.isNotEmpty) {
      await _sincronizarConNube();
    }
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
          // Leer permiso de invitado si soy invitado
          if (!_esDueno && data['permisoInvitado'] != null) {
            _invitadoPuedeEditar = data['permisoInvitado'] == true;
          }

          // Mezclar productos por timestamp más reciente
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

          // Mezclar historial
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

        // Subir estado combinado a Firebase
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

  Future<void> _finalizarVentaCliente(int totalVenta, int recibido) async {
    final resumenItems = _carrito
        .map((i) => '${i.cantidad}x ${i.producto.nombre}')
        .join(', ');
    final devuelta = recibido > 0 ? recibido - totalVenta : 0;

    _agregarRegistroHistorial(
      tipo: 'venta',
      titulo: 'Venta Cliente #$_numeroCliente • ${formatearCOP(totalVenta)}',
      detalle: recibido > 0
          ? '$resumenItems (Pagó: ${formatearCOP(recibido)} • Devuelta: ${formatearCOP(devuelta)})'
          : resumenItems,
    );

    _carrito.clear();
    _numeroCliente++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('numero_cliente', _numeroCliente);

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
              content: Text('${prod.nombre} agregado a Cliente #$_numeroCliente'),
              duration: const Duration(seconds: 1),
            ),
          );
        },
      ),
      CajeroTab(
        productos: _productos,
        carrito: _carrito,
        numeroCliente: _numeroCliente,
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
          const NavigationDestinat
