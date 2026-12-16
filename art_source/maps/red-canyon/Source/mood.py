import bpy
def mist(sc):
 for mat in bpy.data.materials:
  if not mat.use_nodes:continue
  nt=mat.node_tree; nodes=nt.nodes;L=nt.links.new
  output=next((x for x in nodes if x.type=='OUTPUT_MATERIAL' and x.is_active_output),None)
  if not output or not output.inputs[0].links:continue
  surf=output.inputs[0].links[0].from_socket
  def make(t,x,y):
   n=nodes.new(t);n.location=(x,y);return n
  cam=make('ShaderNodeCameraData',-140,-910)
  ran=make('ShaderNodeMapRange',65,-900);ran.inputs[1].default_value=108;ran.inputs[2].default_value=1550;ran.inputs[4].default_value=.81
  ran.interpolation_type='SMOOTHERSTEP';L(cam.outputs['View Distance'],ran.inputs[0])
  path=make('ShaderNodeLightPath',92,-500)
  mul=make('ShaderNodeMath',328,-540);mul.operation='MULTIPLY';L(path.outputs['Is Camera Ray'],mul.inputs[0]);L(ran.outputs[0],mul.inputs[1])
  em=make('ShaderNodeEmission',356,-260);em.inputs[0].default_value=(.895,.659,.462,1)
  direction=make('ShaderNodeNewGeometry',-720,-1400)
  cosine=make('ShaderNodeVectorMath',-480,-1400);cosine.operation='DOT_PRODUCT'
  L(direction.outputs['Incoming'],cosine.inputs[0]);cosine.inputs[1].default_value=(0,0,1)
  top=make('ShaderNodeMapRange',-235,-1400);top.inputs[1].default_value=.16;top.inputs[2].default_value=.73;top.inputs[3].default_value=1;top.inputs[4].default_value=.065;top.interpolation_type='SMOOTHERSTEP'
  L(cosine.outputs['Value'],top.inputs[0])
  limit=make('ShaderNodeMath',540,-754);limit.operation='MULTIPLY';L(top.outputs[0],limit.inputs[0]);L(mul.outputs[0],limit.inputs[1])
  # Far atmospheric extinction suppresses local highlights and emission before
  # scattering. Looking down on the board through a short vertical air column
  # restores the individual materials.
  band=make('ShaderNodeMapRange',114,-1180);band.inputs[1].default_value=800;band.inputs[2].default_value=1190;band.interpolation_type='SMOOTHERSTEP';L(cam.outputs['View Distance'],band.inputs[0])
  silhouette=make('ShaderNodeEmission',146,-280);silhouette.inputs[0].default_value=(.084,.049,.043,1)
  dry=make('ShaderNodeMath',324,-1260);dry.operation='MULTIPLY';L(band.outputs[0],dry.inputs[0]);L(top.outputs[0],dry.inputs[1])
  atten=make('ShaderNodeMath',528,-1220);atten.operation='MULTIPLY';L(dry.outputs[0],atten.inputs[0]);L(path.outputs['Is Camera Ray'],atten.inputs[1])
  mask=make('ShaderNodeMixShader',420,442);L(atten.outputs[0],mask.inputs[0]);L(surf,mask.inputs[1]);L(silhouette.outputs[0],mask.inputs[2]);surf=mask.outputs[0]
  mix=make('ShaderNodeMixShader',622,280);L(limit.outputs[0],mix.inputs[0]);L(surf,mix.inputs[1]);L(em.outputs[0],mix.inputs[2]);output.location=(885,310);L(mix.outputs[0],output.inputs[0])
