// Opções de entrega e preço para um CEP: /api/frete?cep=15500000
import { opcoes } from './_frete.js';

export default function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  return res.status(200).json({ opcoes: opcoes(req.query.cep) });
}
